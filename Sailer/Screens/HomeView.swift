import SailerKit
import SwiftUI

/// The site's front page, or whatever was chosen in the menu, that slides over it.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.path) {
            root.navigationDestination(for: AppModel.Route.self) { destination($0) }
        }
        .overlay { DrawerView() }
        .fullScreenCover(item: $app.cover) { cover in
            Themed {
                switch cover {
                case .image(let url, let name, let small): ImageScreen(url: url, name: name, small: small)
                case .pdf(let url, let name): PDFScreen(url: url, name: name)
                case .scanner(let url): ScannerView(url: url)
                }
            }
            .environment(app)
            .environment(app.settings)
            .overlay(alignment: .bottom) { ToastView().environment(app) }
        }
        .sheet(item: Binding(get: { app.download.map(DownloadedFile.init) }, set: { app.download = $0?.url })) { FilePreview(url: $0.url).ignoresSafeArea() }
        .sheet(item: $app.report) { ReportView(report: $0) }
    }

    @ViewBuilder private var root: some View {
        switch app.root {
        case .loading: LoadingView().toolbar { menuButton }.sailerBar(palette).navigationTitle("Sailer")
        case .offline:
            FailureView(title: tr("offline_title"), message: tr("offline_message")) { app.goHome() }
                .toolbar {
                    menuButton
                    ToolbarItem(placement: .topBarTrailing) { Menu { ReportButton() } label: { Image(systemName: "ellipsis.circle") } }
                }
                .sailerBar(palette).navigationTitle("Sailer")
        case .page(let page): PageScreen(page: page).id(ObjectIdentifier(page)).toolbar { menuButton }
        case .web(let url): WebScreen(url: url).id(url).toolbar { menuButton }
        }
    }

    private var menuButton: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { withAnimation(.snappy) { app.isMenuOpen = true } } label: { Image(systemName: "line.3.horizontal") }.accessibilityLabel(tr("drawer_open"))
        }
    }

    @ViewBuilder private func destination(_ route: AppModel.Route) -> some View {
        switch route {
        case .page(let url, let post): PushedPage(url: url, post: post)
        case .calendar(let address): CalendarScreen(address: address)
        case .web(let url): WebScreen(url: url)
        case .settings: SettingsView()
        case .themes: ThemesView()
        case .about: AboutView()
        }
    }
}

/// A page over another. It keeps its own model, so that it's as it was when coming back to it.
private struct PushedPage: View {
    let url: String
    let post: [FormValue]?
    @Environment(AppModel.self) private var app
    @State private var page: PageModel?

    var body: some View {
        ZStack {
            Color.clear
            if let page { PageScreen(page: page) }
        }
        .onAppear { if page == nil { page = PageModel(url, post: post, client: app.client, activity: app.activity, host: app) } }
    }
}

private struct DownloadedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The site's menu: the user, their courses and groups, and the app's own screens.
struct DrawerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @State private var drag: CGFloat = 0
    @State private var isLeaving = false

    var body: some View {
        GeometryReader { room in
            let width = min(room.size.width * 0.84, 340)
            ZStack(alignment: .leading) {
                if app.isMenuOpen {
                    Color.black.opacity(0.45 * Double(1 + drag / width)).ignoresSafeArea().onTapGesture { close() }
                        .accessibilityLabel(tr("drawer_close")).accessibilityAddTraits(.isButton).transition(.opacity)
                    content.frame(width: width).background(Color(palette.surface).ignoresSafeArea())
                        .offset(x: drag)
                        .gesture(DragGesture(minimumDistance: 16)
                            .onChanged { if abs($0.translation.width) > abs($0.translation.height) || drag != 0 { drag = min($0.translation.width, 0) } }
                            .onEnded { it in if it.predictedEndTranslation.width < -width / 2 { close() } else { withAnimation(.snappy) { drag = 0 } } })
                        .transition(.move(edge: .leading))
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { close() }
                } else if app.path.isEmpty {
                    // From the left edge, where there's nothing to go back to.
                    Color.clear.frame(width: 18).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.width > 40 { withAnimation(.snappy) { app.isMenuOpen = true } } })
                        .accessibilityHidden(true)
                }
            }
        }
        .onChange(of: app.isMenuOpen) { _, isOpen in if isOpen { drag = 0; app.menuOpened() } }
        .alert(tr("logout_confirm_title"), isPresented: $isLeaving) {
            Button(tr("nav_logout"), role: .destructive) { Task { await app.signOut() } }
            Button(tr("cancel"), role: .cancel) {}
        } message: { Text(tr("logout_confirm_message")) }
    }

    private func close() { withAnimation(.snappy) { app.isMenuOpen = false } }

    private func go(_ route: AppModel.Route) {
        close()
        app.path = [route]
    }

    private var content: some View {
        ScrollView {
            // Not a lazy one: it leaves the rows of every list but the first undrawn.
            VStack(alignment: .leading, spacing: 0) {
                header
                appRow("nav_home", "house") { app.show(SiteRoutes.home) }
                if let schedule = app.menu?.user?.schedule { appRow("nav_schedule", "calendar") { app.show(schedule) } }
                ForEach(Array((app.menu?.sections ?? []).enumerated()), id: \.offset) { _, section in
                    line
                    if !section.title.isEmpty {
                        Text(section.title).font(.footnote.weight(.semibold)).foregroundStyle(Color(palette.onSurfaceMuted))
                            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                    }
                    ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                        MenuRow(row: row, list: section.id)
                        ForEach(Array(row.groups.enumerated()), id: \.offset) { _, group in MenuRow(row: group, isInner: true) }
                    }
                }
                line
                ForEach(Array((app.menu?.actions ?? []).filter { !$0.isLogout }.enumerated()), id: \.offset) { _, row in MenuRow(row: row) }
                appRow("nav_settings", "gearshape") { go(.settings) }
                appRow("nav_about", "info.circle") { go(.about) }
                appRow("nav_logout", "rectangle.portrait.and.arrow.right") { isLeaving = true }
            }
            .padding(.bottom, 24)
        }
        .refreshable { await app.refreshMenu() }
        // So that what scrolls doesn't run into the clock, white as on the header.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(Color(palette.toolbar), ignoresSafeAreaEdges: .top) }
    }

    private var line: some View { Color(palette.divider).frame(height: 1).padding(.vertical, 8) }

    private var header: some View {
        HStack(alignment: .bottom) {
            Button { if let user = app.menu?.user { app.show(user.href) } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    ZStack {
                        if let avatar = app.menu?.user?.avatar { SiteImage(url: avatar, shape: .square(56)) } else { BoatView().padding(8).background(.white.opacity(0.25)) }
                    }
                    .frame(width: 56, height: 56).clipShape(Circle())
                    Text(app.menu?.user?.name ?? "Sailer").font(.headline).padding(.top, 8)
                    Text(app.username).font(.footnote)
                }
                .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            if let doodle = app.menu?.doodle {
                Button { if let link = doodle.href { close(); app.open(link) } } label: { SiteImage(url: doodle.image, shape: .whole(96)).frame(maxWidth: 96, maxHeight: 96) }
                    .accessibilityLabel(doodle.title)
            }
        }
        .foregroundStyle(Color(palette.onToolbar))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(palette.toolbar).padding(.top, -400))
        .padding(.bottom, 8)
    }

    private func appRow(_ key: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon).frame(width: 24).foregroundStyle(Color(palette.onSurfaceMuted))
                Text(tr(key))
                Spacer()
            }
            .padding(.horizontal, 16).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A course, a community or a group, with its news.
private struct MenuRow: View {
    let row: SiteMenu.Row
    /// The list it's in, whose news are all unfolded at once.
    var list = ""
    var isInner = false
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { if let link = row.href { app.show(link) } } label: {
                    HStack(spacing: 16) {
                        SiteImage(url: app.icon(of: row), shape: .square(24), tint: row.isGlyph ? Color(palette.onSurfaceMuted) : nil).frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.label).font(isInner ? .subheadline : .body).foregroundStyle(Color(row.isSelected ? palette.primary : palette.onSurface))
                            if !row.sub.isEmpty { Text(row.sub).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, isInner ? 40 : 16).padding(.vertical, 8).frame(minHeight: isInner ? 44 : 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(row.href == nil)
                .accessibilityAddTraits(row.isSelected ? .isSelected : [])
                if !row.badge.isEmpty { badge }
            }
            .background(row.isSelected ? Color(palette.primary).opacity(0.18) : .clear)
            if row.isOpen {
                ForEach(Array(row.news.enumerated()), id: \.offset) { _, news in
                    Button { if let link = news.href { app.show(link) } } label: {
                        HStack(spacing: 12) {
                            SiteImage(url: news.icon, shape: .square(20)).frame(width: 20, height: 20)
                            Text(news.label).font(.subheadline).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            if !news.badge.isEmpty { Text(news.badge).font(.caption.bold()).foregroundStyle(Color(palette.accentText)) }
                        }
                        .padding(.leading, 56).padding(.trailing, 16).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var badge: some View {
        Button { if row.news.isEmpty { if let link = row.href { app.show(link) } } else { withAnimation(.snappy) { app.toggleNews(list) } } } label: {
            HStack(spacing: 4) {
                Text(row.badge).font(.caption.bold())
                if !row.news.isEmpty { Image(systemName: "chevron.down").font(.caption2.bold()).rotationEffect(.degrees(row.isOpen ? 180 : 0)) }
            }
            .foregroundStyle(Color(palette.onAccent)).padding(.horizontal, 8).frame(minHeight: 22).background(Color(palette.accent), in: Capsule())
            .padding(.horizontal, 12).tappable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("menu_unread", row.badge))
        .accessibilityValue(row.news.isEmpty ? "" : tr(row.isOpen ? "menu_unfolded" : "menu_folded"))
    }
}
