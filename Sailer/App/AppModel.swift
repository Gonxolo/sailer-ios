import SailerKit
import SwiftUI

/// Where the app is, and what its screens share.
@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case welcome, login(isExpired: Bool), home }

    /// What's under the menu.
    enum Root {
        case loading, offline
        case page(PageModel)
        /// The site itself, for what has no native version.
        case web(String)
    }

    /// A screen opened over it.
    enum Route: Hashable {
        case page(String, [FormValue]?)
        case calendar(CalendarAddress)
        case web(String)
        case settings, themes, about
    }

    enum Cover: Identifiable {
        /// `small` is what there is of a person's photo if there's none larger.
        case image(String, name: String, small: String? = nil)
        case pdf(String, name: String)
        case scanner(String)

        var id: String {
            switch self {
            case .image(let url, _, _), .pdf(let url, _), .scanner(let url): url
            }
        }
    }

    struct Toast: Equatable {
        let id = UUID()
        let text: String
        var action: String?
        var run: (@MainActor () -> Void)?
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    let settings = AppSettings.shared
    let activity = SiteActivity()
    let web = SiteWeb()
    let client: SiteClient

    private(set) var phase: Phase
    private(set) var root = Root.loading
    var path: [Route] = []
    var cover: Cover?
    var isMenuOpen = false
    var toast: Toast?
    /// The sign-in page is on screen, for its check against bots.
    private(set) var isCheckShown = false
    /// A file downloaded, to be seen or sent somewhere.
    var download: URL?
    /// A bug report to be reviewed and sent.
    var report: BugReport?
    @ObservationIgnored let crashes = CrashListener()

    private(set) var menu: SiteMenu?
    private(set) var groupIcons: [String: String]
    private(set) var isRefreshingMenu = false
    private(set) var username: String
    /// Goes up when the session starts again: whoever was left without its page asks for it.
    private(set) var sessions = 0
    private(set) var isEntering = false

    @ObservationIgnored private var isMenuOld = false
    @ObservationIgnored private var wantsMenu = false
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var entered: Date?
    /// A link from another app, waiting for the site to be there.
    @ObservationIgnored private var pendingLink: String?

    init() {
        #if READ_ONLY
        client = SiteClient(web, isReadOnly: true)
        #else
        client = SiteClient(web)
        #endif
        let saved = Credentials.read()
        username = saved?.username ?? ""
        phase = saved != nil ? .home : settings.isWelcomed ? .login(isExpired: false) : .welcome
        groupIcons = UserDefaults.standard.dictionary(forKey: Self.iconsKey) as? [String: String] ?? [:]
        // Until the site tells otherwise, the one seen last time.
        menu = saved == nil ? nil : (try? String(contentsOf: Self.menuFile, encoding: .utf8)).flatMap(SiteMenu.init)
        web.onMessage = { [weak self] in self?.receive($0) }
        web.onCheck = { [weak self] in self?.isCheckShown = $0 }
        ImageStore.shared.session = web
        watchForCrashes()
    }

    // --- The session ---

    func start() async {
        if hasStarted { return }
        hasStarted = true
        if phase == .home { await enter() }
    }

    func welcomed() {
        settings.isWelcomed = true
        settings.updateIcon()
        phase = .login(isExpired: false)
    }

    func signIn(_ username: String, _ password: String, onSubmitted: () -> Void) async -> SiteWeb.SignIn {
        let result = await web.signIn(username, password, onSubmitted: onSubmitted)
        if result == .success {
            Credentials.save(username, password)
            self.username = username
        }
        return result
    }

    func signedIn() async {
        settings.isWelcomed = true
        (root, path) = (.loading, [])
        withAnimation { phase = .home }
        await enter()
    }

    /// Opens the site and shows its front page.
    func enter() async {
        if isEntering { return }
        isEntering = true
        defer { isEntering = false }
        let isFirst: Bool = switch root {
        case .loading, .offline: true
        case .page, .web: false
        }
        if isFirst { root = .loading }
        switch await web.enter() {
        case .ready(let url):
            entered = Date()
            sessions += 1
            if isFirst {
                show(url)
                if let link = pendingLink { open(link) }
                pendingLink = nil
            }
            await web.readMenu()
        case .offline: if isFirst { root = .offline } else {
            say(tr("page_error_network"))
            sessions += 1
        }
        case .signIn(let isExpired):
            path = []
            cover = nil
            withAnimation { phase = .login(isExpired: isExpired) }
        }
    }

    func signOut() async {
        let link = menu?.actions.first(where: \.isLogout)?.href
        Credentials.clear()
        (menu, path, cover, isMenuOpen, root, entered) = (nil, [], nil, false, .loading, nil)
        pendingLink = nil
        groupIcons = [:]
        UserDefaults.standard.removeObject(forKey: Self.iconsKey)
        try? FileManager.default.removeItem(at: Self.menuFile)
        try? FileManager.default.removeItem(at: Self.calendars)
        Downloads.clear()
        forgetPages()
        ImageStore.shared.clear()
        await web.signOut(link)
        withAnimation { phase = .login(isExpired: false) }
    }

    /// Something in the settings changed.
    func preferencesChanged() {
        settings.updateIcon()
        guard phase == .home, !isEntering else { return }
        Task {
            await web.preferencesChanged()
            sessions += 1
        }
    }

    // --- The menu ---

    /// Native pages don't bring the menu, and reading them changes its bubbles.
    func menuOpened() { if isMenuOld { Task { await web.refreshMenu() } } }
    func pageShown() { isMenuOld = true }

    func refreshMenu() async {
        if case .offline = root { return await enter() }
        isRefreshingMenu = true
        wantsMenu = true
        await web.refreshMenu()
        for _ in 0..<100 where isRefreshingMenu { try? await Task.sleep(for: .milliseconds(100)) }
        isRefreshingMenu = false
    }

    private func receive(_ message: String) {
        guard phase == .home else { return }
        isRefreshingMenu = false
        // Not asked for by the user: the menu just stays as it was.
        let isWanted = wantsMenu
        wantsMenu = false
        switch message {
        case SiteScripts.refreshFailed: if isWanted { say(tr("menu_error_network")) }
        case SiteScripts.refreshLoggedOut: if isWanted { sessionExpired() }
        default:
            guard let menu = SiteMenu(message) else { return }
            isMenuOld = false
            self.menu = menu
            try? Data(message.utf8).write(to: Self.menuFile, options: [.atomic, .completeFileProtection])
            Task { await findGroupIcons() }
        }
    }

    func toggleNews(_ id: String) {
        menu = menu?.togglingNews(id)
        Task { await web.toggleNews(id) }
    }

    func icon(of row: SiteMenu.Row) -> String? {
        row.icon ?? menu?.user.flatMap { user in row.href.flatMap { GroupRoles.key(user: user.href, group: $0) } }.flatMap { groupIcons[$0] }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The menu doesn't say what the user is in their groups: each is asked once, and kept.
    private func findGroupIcons() async {
        guard let menu, let user = menu.user?.href else { return }
        for group in menu.sections.flatMap(\.rows).flatMap(\.groups) where group.icon == nil {
            guard let href = group.href, let key = GroupRoles.key(user: user, group: href), groupIcons[key] == nil,
                  let loaded = try? await client.page(GroupRoles.members(of: href)), let page = try? PageParser.parse(loaded.html, loaded.url) else { continue }
            groupIcons[key] = GroupRoles.icon(in: page, user: user) ?? ""
            UserDefaults.standard.set(groupIcons, forKey: Self.iconsKey)
        }
    }

    // --- Going places ---

    /// Shows `url` under the menu, closing what was over it.
    func show(_ url: String) {
        path = []
        isMenuOpen = false
        if SiteRoutes.isScanner(url) { cover = .scanner(url) } else if let address = CalendarAddress(url) {
            if case .loading = root { showWeb(SiteRoutes.home) }
            path = [.calendar(address)]
        } else if SiteRoutes.isNative(url) { root = .page(PageModel(url, client: client, activity: activity, host: self)) } else if SiteRoutes.isSite(url), !SiteRoutes.isDownload(url) { showWeb(url) } else { open(url) }
    }

    private func showWeb(_ url: String) { root = .web(url) }

    func goHome() {
        (path, isMenuOpen, root) = ([], false, .loading)
        Task { await enter() }
    }

    /// Opens any link found on the site with whatever shows it best, over what's on screen.
    func open(_ url: String) {
        if SiteRoutes.isScanner(url) { cover = .scanner(url) } else if let address = CalendarAddress(url) { path.append(.calendar(address)) } else if SiteRoutes.isNative(url) { path.append(.page(url, nil)) } else if SiteRoutes.isDownload(url) { startDownload(url) } else if SiteRoutes.isSite(url) { path.append(.web(url)) } else { openOutside(url) }
    }

    /// `link`, once confirmed if it needs to be.
    func open(_ link: Link) {
        if link.isDownload { startDownload(link.url, link.post) } else if let post = link.post { path.append(.page(link.url, post)) } else { open(link.url) }
    }

    /// Opens what the share sheet's button sent (`OpenInSailer`), or keeps it until there's a session.
    func openShared(_ url: URL) {
        guard let link = SiteRoutes.handedOver(url) else { return }
        let isHome = link == SiteRoutes.home
        switch root {
        case .page where phase == .home, .web where phase == .home:
            (cover, isMenuOpen, download) = (nil, false, nil)
            if isHome { show(link) } else { open(link) }
        default:
            pendingLink = isHome ? nil : link
            if phase == .home, case .offline = root { goHome() }
        }
    }

    func openWeb(_ url: String) { path.append(.web(url)) }

    func openOutside(_ url: String) {
        guard let address = SiteURL.url(url), ["http", "https", "mailto", "tel"].contains(address.scheme?.lowercased() ?? "") else { return }
        UIApplication.shared.open(address) { isOpen in if !isOpen { Task { @MainActor in self.say(tr("page_no_app")) } } }
    }

    func open(_ preview: Preview) { cover = preview.isImage ? .image(preview.url, name: preview.name) : .pdf(preview.url, name: preview.name) }

    func openPhoto(of person: Person) {
        guard let photo = person.largePhoto ?? person.photo else { return }
        cover = .image(photo, name: person.name, small: person.photo)
    }

    func startDownload(_ url: String, _ post: [FormValue]? = nil) {
        say(tr("page_downloading"))
        Task {
            do {
                let file = try await Downloads.save(client.download(url, post: post), from: url)
                toast = Toast(text: tr("page_downloaded", file.lastPathComponent), action: tr("page_open")) { self.download = file }
            } catch SiteError.outside(let address) {
                toast = nil
                openOutside(address)
            } catch { say(tr(error as? SiteError == .notLoggedIn ? "page_error_session" : "page_download_failed")) }
        }
    }

    // --- Files ---

    static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    static let calendars = caches.appendingPathComponent("calendars")
    private static let menuFile = caches.appendingPathComponent("menu.json")
    private static let iconsKey = "group_icons"
}

extension AppModel: PageHost {
    func text(_ key: String, _ arguments: [CVarArg]) -> String { Texts.text(key, arguments) }
    func say(_ text: String) { toast = Toast(text: text) }
    func sessionExpired() {
        // Just signed in, and still not let in: again and again wouldn't help.
        if let entered, Date().timeIntervalSince(entered) < 15 { return }
        Task { await enter() }
    }

    private func isRoot(_ page: PageModel) -> Bool { if case .page(let it) = root { it === page } else { false } }

    func page(_ page: PageModel, isNotNative url: String) {
        let calendar = CalendarAddress(url)
        if isRoot(page) {
            // A calendar goes over something: whatever the site starts with.
            showWeb(calendar == nil ? url : SiteRoutes.home)
            if let calendar { path.append(.calendar(calendar)) }
        } else if !path.isEmpty { path[path.count - 1] = calendar.map(Route.calendar) ?? .web(url) }
    }

    func page(_ page: PageModel, leadsOutside url: String) {
        if !isRoot(page), !path.isEmpty { path.removeLast() }
        openOutside(url)
    }

    // The screen it was opened from loads again on its own.
    func page(_ page: PageModel, saved url: String) { if isRoot(page) { show(url) } else if !path.isEmpty { path.removeLast() } }
}

/// What's downloaded, each file with its own name.
enum Downloads {
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("downloads")

    static func save(_ download: SiteClient.Download, from url: String) throws -> URL {
        // Only a name: never a way to another folder.
        let last = download.name ?? SiteURL.url(url)?.lastPathComponent ?? ""
        let name = last.components(separatedBy: CharacterSet(charactersIn: "/\\:")).last.flatMap { $0.isEmpty || $0.hasPrefix(".") ? nil : $0 } ?? "archivo"
        let place = folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let file = place.appendingPathComponent(name)
        try FileManager.default.moveItem(at: download.file, to: file)
        return file
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}
