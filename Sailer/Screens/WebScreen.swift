import SailerKit
import SwiftUI
import WebKit

/// The site itself, for what has no native version.
struct WebScreen: View {
    let url: String
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @State private var web = WebModel()

    var body: some View {
        ZStack {
            HiddenWebView(webView: web.webView).ignoresSafeArea(edges: .bottom).opacity(web.failure == nil ? 1 : 0)
            if let failure = web.failure { FailureView(message: failure) { web.reload() } }
        }
        .overlay(alignment: .top) { if web.isLoading { ProgressView().progressViewStyle(.linear).tint(Color(palette.accentText)) } }
        .toolbar {
            ToolbarItem(placement: .principal) { PlaceTitle(place: web.place ?? SitePlace(title: "U-Cursos", sections: [], actions: [])) { app.show($0) } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(Array((web.place?.actions ?? []).enumerated()), id: \.offset) { _, it in Button(it.label) { app.open(it.url) } }
                    if web.canGoBack { Button { web.webView.goBack() } label: { Label(tr("scanner_back"), systemImage: "chevron.left") } }
                    Button { web.reload() } label: { Label(tr("calendar_reload"), systemImage: "arrow.clockwise") }
                    ReportButton { (web.webView.url?.absoluteString ?? url, await SiteWeb.evaluate(SiteScripts.source, in: web.webView)) }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sailerBar(palette)
        .task(id: app.sessions) { await web.show(url, in: app) }
        .onAppear { app.pageShown() }
        .alert(web.question?.text ?? "", isPresented: Binding(get: { web.question != nil }, set: { if !$0 { web.answer(false) } })) {
            Button(tr("ok")) { web.answer(true) }
            if web.question?.isAlert == false { Button(tr("cancel"), role: .cancel) { web.answer(false) } }
        }
    }
}

@MainActor @Observable
final class WebModel: NSObject {
    struct Question {
        let text: String
        let isAlert: Bool
        let answer: (Bool) -> Void
    }

    let webView = WKWebView(frame: .zero, configuration: SiteWeb.configuration())
    private(set) var place: SitePlace?
    private(set) var isLoading = false
    private(set) var failure: String?
    private(set) var canGoBack = false
    private(set) var question: Question?
    @ObservationIgnored private weak var app: AppModel?
    @ObservationIgnored private var start = ""
    @ObservationIgnored private var sessionSeen = -1

    func show(_ url: String, in app: AppModel) async {
        if sessionSeen == app.sessions { return }
        let isFirst = self.app == nil
        (self.app, start, sessionSeen) = (app, url, app.sessions)
        if isFirst {
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.allowsBackForwardNavigationGestures = true
            webView.isOpaque = false
            webView.configuration.userContentController.add(MessageRelay { [weak self] in if let place = SitePlace($0) { self?.place = place } }, name: SiteScripts.handler)
            let refresh = UIRefreshControl()
            refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
            webView.scrollView.refreshControl = refresh
            await SiteWeb.keepTrackersOut(of: webView)
        }
        load()
    }

    @objc private func pulled() { reload() }

    func reload() { load() }

    private func load() {
        failure = nil
        // Where it was, unless it was thrown out of it.
        let now = webView.url?.absoluteString
        guard let address = SiteURL.url(now.flatMap { SiteRoutes.isSite($0) && !$0.contains("/login") ? $0 : nil } ?? start) else { return }
        isLoading = true
        webView.load(URLRequest(url: address))
    }

    func answer(_ isYes: Bool) {
        let asked = question
        question = nil
        asked?.answer(isYes)
    }
}

extension WebModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let app, let url = action.request.url?.absoluteString, action.targetFrame?.isMainFrame != false else { return decisionHandler(.allow) }
        if SiteRoutes.isScanner(url) || SiteRoutes.isDownload(url) {
            decisionHandler(.cancel)
            isLoading = false
            // What's downloaded by sending something can't be asked for again.
            return app.open(url)
        }
        // Tapped: what has a native version goes to it, what's elsewhere to the browser.
        if action.navigationType == .linkActivated {
            let isSamePage = url.components(separatedBy: "#")[0] == webView.url?.absoluteString.components(separatedBy: "#")[0]
            if !SiteRoutes.isSite(url) || (!isSamePage && (SiteRoutes.isNative(url) || CalendarAddress(url) != nil)) {
                decisionHandler(.cancel)
                return app.open(url)
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        if response.isForMainFrame, !response.canShowMIMEType || disposition.lowercased().hasPrefix("attachment"), let url = response.response.url?.absoluteString {
            decisionHandler(.cancel)
            isLoading = false
            app?.startDownload(url)
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { isLoading = true }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished()
        failure = nil
        webView.evaluateJavaScript(SiteScripts.readPlace)
        Task {
            if webView.url?.absoluteString.contains("/login") == true { app?.sessionExpired() } else if await SiteWeb.evaluate(SiteScripts.isLoggedOut, in: webView) == "1" { app?.sessionExpired() }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    private func finished() {
        isLoading = false
        canGoBack = webView.canGoBack
        webView.scrollView.refreshControl?.endRefreshing()
    }

    private func failed(_ error: Error) {
        finished()
        let error = error as NSError
        // Left for another page, or made a download.
        if error.code == NSURLErrorCancelled || error.domain == "WebKitErrorDomain" { return }
        failure = tr("page_error_network")
    }
}

extension WebModel: WKUIDelegate {
    // The site's "are you sure?"
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
        answer(false)
        question = Question(text: message, isAlert: true) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
        answer(false)
        question = Question(text: message, isAlert: false, answer: completionHandler)
    }

    // Links that open a new window.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url?.absoluteString { app?.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == "www.u-cursos.cl" ? .prompt : .deny)
    }
}
