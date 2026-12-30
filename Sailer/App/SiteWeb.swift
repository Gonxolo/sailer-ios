import SailerKit
import SwiftUI
import WebKit

/// The web view that signs in, keeps the session and reads the site's menu. It's
/// never seen: `SiteClient` asks for the pages with its cookies.
@MainActor
final class SiteWeb: NSObject {
    enum SignIn { case success, wrongPassword, network, unexpected
        /// The sign-in page's check against bots didn't pass.
        case blocked
    }
    enum Entrance { case ready(String), offline, signIn(isExpired: Bool) }

    let webView: WKWebView
    /// The site's menu, as `SiteScripts.readMenu` posts it, or why there isn't one.
    var onMessage: ((String) -> Void)?
    /// Whether the user has to see the page, to pass its check against bots.
    var onCheck: ((Bool) -> Void)?

    private var isCheckCancelled = false
    private var agent: String?
    private var isPrepared = false
    private var arrival: CheckedContinuation<Bool, Never>?
    /// Something about a page being loaded went wrong since this was last cleared.
    private var hasFailed = false
    // Changes to the site's preferences already asked for, so that one it doesn't
    // take can't have it loading forever.
    private var asked: Set<String> = []

    override init() {
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 700), configuration: Self.configuration())
        super.init()
        webView.navigationDelegate = self
        webView.configuration.userContentController.add(MessageRelay { [weak self] in self?.onMessage?($0) }, name: SiteScripts.handler)
    }

    // --- Web views in general ---

    /// For a web view with the app's session and the site's own bars hidden.
    static func configuration(allowsPresence: Bool = false) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        var scripts = [SiteScripts.bridge, SiteScripts.notTheirApp, SiteScripts.hideChrome]
        if !allowsPresence { scripts.append(SiteScripts.noPresence) }
        // Only in the site's own pages: the sign-in is another's.
        let source = "if (/(^|\\.)u-cursos\\.cl$/.test(location.hostname)) {\n" + scripts.joined(separator: "\n") + "\n}"
        configuration.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        return configuration
    }

    /// Blocks the site's trackers in `webView`; to be waited for before it loads anything.
    static func keepTrackersOut(of webView: WKWebView, allowsPresence: Bool = false) async {
        let name = allowsPresence ? "trackers-presence" : "trackers"
        let rules: WKContentRuleList? = await withCheckedContinuation { done in
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: name, encodedContentRuleList: Trackers.rules(allowsPresence: allowsPresence)) { list, error in
                if let error { assertionFailure("\(error)") }
                done.resume(returning: list)
            }
        }
        if let rules { webView.configuration.userContentController.add(rules) }
    }

    /// What `script` evaluates to, as text; nil if it's null or doesn't answer.
    static func evaluate(_ script: String, in webView: WKWebView) async -> String? {
        await withCheckedContinuation { done in
            webView.evaluateJavaScript(script) { value, _ in
                switch value {
                case let text as String: done.resume(returning: text)
                case let number as NSNumber: done.resume(returning: number.stringValue)
                default: done.resume(returning: nil)
                }
            }
        }
    }

    // Booleans come as numbers.
    private func isTrue(_ script: String) async -> Bool? { await Self.evaluate(script, in: webView).map { $0 == "1" } }

    // --- Loading ---

    private func load(_ url: String) async -> Bool {
        guard let address = URL(string: url) else { return false }
        return await arriving { self.webView.load(URLRequest(url: address, timeoutInterval: Self.patience)) }
    }

    /// Waits for the page that `start` leads to; false if it doesn't come.
    private func arriving(_ start: () -> Void) async -> Bool {
        hasFailed = false
        arrival?.resume(returning: false)
        arrival = nil
        let limit = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            if !Task.isCancelled { self?.arrived(false) }
        }
        defer { limit.cancel() }
        return await withCheckedContinuation { done in
            arrival = done
            start()
        }
    }

    private func arrived(_ isFine: Bool) {
        if !isFine { hasFailed = true }
        arrival?.resume(returning: isFine)
        arrival = nil
    }

    /// Before the first page, whether that's the site or the sign-in.
    private func prepare() async {
        if isPrepared { return }
        await Self.keepTrackersOut(of: webView)
        agent = await Self.evaluate("navigator.userAgent", in: webView)
        isPrepared = true
    }

    /// Opens the site, signing in again with what's saved if the session ended.
    func enter() async -> Entrance {
        await prepare()
        asked = []
        await setThemeCookie()
        var wait = 1.5
        for attempt in 0...Self.attempts {
            let hasLoaded = await load(SiteRoutes.home)
            if hasLoaded, let url = webView.url?.absoluteString, !url.contains("/login"), await isTrue(SiteScripts.isLoggedOut) == false {
                return .ready(await syncPreferences(from: url))
            }
            if attempt == Self.attempts { return hasLoaded ? .signIn(isExpired: true) : .offline }
            guard let saved = Credentials.read() else { return .signIn(isExpired: true) }
            try? await Task.sleep(for: .seconds(wait))
            wait = min(wait * 2, 10)
            // Without a network the session may still be good: signing in would throw it away.
            if !hasLoaded { continue }
            switch await signIn(saved.username, saved.password) {
            case .success: await setThemeCookie()
            case .network: if attempt == Self.attempts - 1 { return .offline }
            case .wrongPassword, .unexpected, .blocked: return .signIn(isExpired: true)
            }
        }
        return .offline
    }

    func readMenu() async { _ = await Self.evaluate(SiteScripts.readMenu, in: webView) }
    /// Reads the menu again without loading the page; `onMessage` gets the answer.
    func refreshMenu() async { _ = await Self.evaluate(SiteScripts.refreshMenu, in: webView) }
    func toggleNews(_ id: String) async { _ = await Self.evaluate(SiteScripts.toggleNews(id), in: webView) }

    // --- Signing in ---

    /// Through the site's own form: the password goes nowhere else. `onSubmitted`
    /// is called once the site has it and only its answer is missing.
    func signIn(_ username: String, _ password: String, onSubmitted: () -> Void = {}) async -> SignIn {
        await prepare()
        // From a clean slate, so that half a session can't get in the way.
        await forgetSession()
        guard await load(SiteRoutes.home + "login") else { return .network }

        // It may be a page to accept the site's conditions, that leads to the one with the form.
        if await isTrue(SiteScripts.hasPasswordField) != true {
            let before = webView.url
            guard await isTrue(SiteScripts.acceptAndContinue) == true else { return .unexpected }
            await wait { self.webView.url != before }
            await wait { if self.hasFailed { return true }; return await self.isTrue(SiteScripts.hasPasswordField) == true }
            // For its check against bots to be done.
            try? await Task.sleep(for: .milliseconds(800))
            if hasFailed { return .network }
        }
        // Never over an open connection.
        guard webView.url?.scheme == "https", await isTrue(SiteScripts.fillAndSubmit(username, password)) == true else { return .unexpected }
        onSubmitted()

        // The form going away is the sign that it worked: it may be sent by a
        // script, and lead to any address.
        var end = Date().addingTimeInterval(Self.patience)
        let checkLimit = Date().addingTimeInterval(Self.checkPatience)
        var isChecking = false
        isCheckCancelled = false
        defer { if isChecking { onCheck?(false) } }
        while Date() < end {
            if hasFailed { return .network }
            if isCheckCancelled { return .blocked }
            switch await Self.evaluate(SiteScripts.signInState, in: webView) {
            case "gone":
                try? await Task.sleep(for: .milliseconds(800))
                return hasFailed ? .network : .success
            case "blocked": return .blocked
            case "check":
                // It usually passes on its own; if not, it wants the user.
                if !isChecking, Date() > checkLimit {
                    isChecking = true
                    end = Date().addingTimeInterval(Self.userPatience)
                    onCheck?(true)
                }
            case "sent":
                // Passed: only now does the site have the password.
                if isChecking {
                    isChecking = false
                    end = Date().addingTimeInterval(Self.patience)
                    onCheck?(false)
                }
            default: break
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return isChecking ? .blocked : .wrongPassword
    }

    func cancelCheck() { isCheckCancelled = true }

    private func wait(for condition: () async -> Bool) async {
        let end = Date().addingTimeInterval(Self.patience)
        while Date() < end, await !condition() { try? await Task.sleep(for: .milliseconds(500)) }
    }

    /// Ends the session on the site too, with the menu's own link, and here.
    func signOut(_ url: String?) async {
        if let url, SiteRoutes.isSite(url) { _ = await load(url) }
        await forgetSession()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func forgetSession() async {
        await webView.configuration.websiteDataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    // --- The site's own preferences ---

    private var siteTheme: String {
        let isDark = AppSettings.shared.mode == .auto ? UIScreen.main.traitCollection.userInterfaceStyle == .dark : AppSettings.shared.mode == .dark
        return isDark ? "focus-dark" : "focus"
    }

    /// The theme is just a cookie, so it can be there from the start.
    func setThemeCookie() async {
        guard let cookie = HTTPCookie(properties: [
            .domain: "www.u-cursos.cl", .path: "/", .name: "theme", .value: siteTheme, .secure: "TRUE", .expires: Date().addingTimeInterval(365 * 86400),
        ]) else { return }
        await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
    }

    /// Makes the site's language the app's, with its own switch, and answers where it ends up.
    @discardableResult
    func syncPreferences(from start: String? = nil) async -> String {
        var url = start ?? webView.url?.absoluteString ?? SiteRoutes.home
        for _ in 0..<3 {
            guard SiteRoutes.isSite(url), let found = await Self.evaluate(SiteScripts.preferences, in: webView) else { break }
            let current = found.components(separatedBy: "|")
            if current.count != 3 { break }
            let language = AppSettings.shared.languageCode
            var target: String?
            if current[0] != language, asked.insert("lang=" + language).inserted {
                target = SiteURL.adding(url, [("_hook", "lang"), ("lang", language)])
            } else if current[0] == language, current[2] == "1", AppSettings.shared.siteDefaultLanguage != language, asked.insert("default=" + language).inserted {
                // It offers to keep it as the account's: once per choice, as it asks after every switch.
                AppSettings.shared.siteDefaultLanguage = language
                target = SiteURL.adding(url, [("_hook", "lang"), ("lang", "!")])
            }
            guard let target else { break }
            guard await arriving({ self.webView.evaluateJavaScript(SiteScripts.go(to: target)) }) else { break }
            if let now = webView.url?.absoluteString { url = now }
        }
        // Without the switch, for whoever opens it.
        return url.contains("_hook=lang") ? String(url.prefix { $0 != "?" }) : url
    }

    /// The language was changed: the site may be asked for it again.
    func preferencesChanged() async {
        asked = []
        await setThemeCookie()
        await syncPreferences()
        await readMenu()
    }

    private static let patience = 20.0
    /// For the check against bots to pass on its own, and for the user to do it.
    private static let checkPatience = 5.0
    private static let userPatience = 120.0
    private static let attempts = 3
}

extension SiteWeb: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { arrived(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        // Left for another page, which will tell on its own.
        if (error as NSError).code == NSURLErrorCancelled { return }
        arrived(false)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let status = (response.response as? HTTPURLResponse)?.statusCode, status >= 500 {
            decisionHandler(.cancel)
            arrived(false)
        } else { decisionHandler(.allow) }
    }
}

extension SiteWeb: SiteSession {
    nonisolated func cookies(for url: URL) async -> String? {
        let all = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let host = url.host ?? "", path = url.path.isEmpty ? "/" : url.path
        let fitting = all.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            // What Google Analytics would write: the site has no use for it.
            if cookie.name.hasPrefix("_ga") || cookie.name.hasPrefix("_gid") || cookie.name.hasPrefix("_gcl") { return false }
            return (host == domain || host.hasSuffix("." + domain)) && path.hasPrefix(cookie.path) && (!cookie.isSecure || url.scheme == "https")
        }
        return HTTPCookie.requestHeaderFields(with: fitting)["Cookie"]
    }

    nonisolated func store(_ cookies: [HTTPCookie]) async {
        let store = await webView.configuration.websiteDataStore.httpCookieStore
        for cookie in cookies { await store.setCookie(cookie) }
    }

    nonisolated func userAgent() async -> String? { await agent }
}

/// Hands over what the site's pages post, only from the site itself. A web view
/// holds on to its handlers, so this is all that it holds on to.
final class MessageRelay: NSObject, WKScriptMessageHandler {
    private let receive: @MainActor (String) -> Void

    init(_ receive: @escaping @MainActor (String) -> Void) { self.receive = receive }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let host = message.frameInfo.securityOrigin.host
        guard message.frameInfo.isMainFrame, host == "u-cursos.cl" || host.hasSuffix(".u-cursos.cl"), let text = message.body as? String else { return }
        receive(text)
    }
}

struct HiddenWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
