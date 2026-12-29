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

    var body: some View {
        ZStack {
            switch app.phase {
            case .welcome: WelcomeView().transition(.opacity)
            case .login(let isExpired): LoginView(isExpired: isExpired).transition(.opacity)
            case .home: HomeView().transition(.opacity)
            }
        }
        // The page that signs in and reads the site's menu; behind everything, but
        // in the window: WebKit slows down the scripts of the ones that aren't.
        .background { HiddenWebView(webView: app.web.webView).frame(width: 390, height: 700).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) }
        .overlay(alignment: .bottom) { ToastView() }
        .onOpenURL { app.openShared($0) }
        .task { await app.start() }
    }
}
