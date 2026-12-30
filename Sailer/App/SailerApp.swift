import SwiftUI

@main
struct SailerApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            Themed { RootView() }
                .environment(app)
                .environment(app.settings)
                .environment(\.openURL, OpenURLAction { url in
                    app.open(url.absoluteString)
                    return .handled
                })
                .preferredColorScheme(app.settings.mode.colorScheme)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            signInPage.zIndex(app.isCheckShown ? 1 : -1)
            switch app.phase {
            case .welcome: WelcomeView().transition(.opacity)
            case .login(let isExpired): LoginView(isExpired: isExpired).transition(.opacity)
            case .home: HomeView().transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .onOpenURL { app.openShared($0) }
        .task { await app.start() }
    }

    /// The page that signs in and reads the site's menu; behind everything, but
    /// in the window: WebKit slows down the scripts of the ones that aren't. It
    /// only comes to the front if its check against bots needs the user, always as
    /// the same view so that the page isn't disturbed.
    private var signInPage: some View {
        let isShown = app.isCheckShown
        return Color.clear
            .overlay {
                HiddenWebView(webView: app.web.webView)
                    .frame(width: isShown ? nil : 390, height: isShown ? nil : 700)
                    .padding(.top, isShown ? 52 : 0)
                    .opacity(isShown ? 1 : 0.01)
            }
            .overlay(alignment: .top) {
                if isShown {
                    HStack {
                        Text(tr("bot_check_title")).font(.headline)
                        Spacer()
                        Button(tr("cancel")) { app.web.cancelCheck() }
                    }
                    .padding(.horizontal, 16).frame(height: 52)
                }
            }
            .background { if isShown { Color(palette.background).ignoresSafeArea() } }
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}
