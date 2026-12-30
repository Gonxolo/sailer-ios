import SailerKit
import SwiftUI

/// Sailer's own sign-in form. It hands the username and password to `SiteWeb`,
/// that signs in through the site's real one.
struct LoginView: View {
    let isExpired: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var username = ""
    @State private var password = ""
    @State private var status: String?
    @State private var error: String?
    @State private var shakes = 0
    @State private var scene = SeaView.Scene.login.at(-0.2)
    @State private var isShown = false
    @State private var isLeaving = false
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    var body: some View {
        GeometryReader { room in
            ZStack {
                Color(palette.background).ignoresSafeArea()
                // Not when the form needs its room: with the keyboard open, sideways.
                if focus == nil && room.size.height > 560 { SeaView(scene: scene, speed: status == nil ? 1 : 5).transition(.opacity) }
                ScrollView {
                    form.frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity, minHeight: room.size.height * 0.82)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .opacity(isLeaving ? 0 : 1)
            }
            .animation(.easeOut(duration: 0.15), value: focus == nil)
        }
        .onAppear {
            username = app.username
            withAnimation(isStill ? nil : .timingCurve(.easeOut, duration: 1.5)) { scene = .login }
            withAnimation(isStill ? nil : .spring(duration: 0.8, bounce: 0.4)) { isShown = true }
        }
        .sensoryFeedback(.error, trigger: shakes)
    }

    private var form: some View {
        VStack(spacing: 16) {
            BoatView().frame(width: 88).scaleEffect(isShown ? 1 : 0.2).rotationEffect(.degrees(isShown ? 0 : -40))
            Text("Sailer").font(.largeTitle.bold())
            Text(tr("login_subtitle")).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted)).multilineTextAlignment(.center)
            if isExpired {
                Text(tr("session_expired_message")).font(.subheadline).foregroundStyle(Color(palette.onWarnContainer))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color(palette.warnContainer), in: RoundedRectangle(cornerRadius: 12))
            }
            Group {
                TextField(tr("hint_username"), text: $username)
                    .textContentType(.username).keyboardType(.asciiCapable).submitLabel(.next).focused($focus, equals: .username).onSubmit { focus = .password }
                SecureField(tr("hint_password"), text: $password)
                    .textContentType(.password).submitLabel(.go).focused($focus, equals: .password).onSubmit { signIn() }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .background(Color(palette.surface), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(palette.background.mixed(with: palette.onSurface, 0.25))))
            .disabled(status != nil)
            if let error {
                Text(error).font(.subheadline).foregroundStyle(Color(palette.wrong)).multilineTextAlignment(.center)
                    .keyframeAnimator(initialValue: 0.0, trigger: shakes) { [isStill] view, x in view.offset(x: isStill ? 0 : x) } keyframes: { _ in
                        LinearKeyframe(-8, duration: 0.07)
                        LinearKeyframe(8, duration: 0.07)
                        LinearKeyframe(-6, duration: 0.07)
                        LinearKeyframe(6, duration: 0.07)
                        LinearKeyframe(0, duration: 0.07)
                    }
            }
            Button(action: signIn) {
                HStack(spacing: 10) {
                    if status != nil { ProgressView().tint(Color(palette.onSurfaceMuted)) }
                    Text(tr(status == nil ? "action_login" : "login_loading"))
                }
            }
            .buttonStyle(FilledButton())
            .disabled(status != nil || isLeaving)
            Text(status ?? tr("credentials_storage_notice")).font(.footnote).foregroundStyle(Color(palette.onSurfaceMuted)).multilineTextAlignment(.center)
        }
        .opacity(isShown ? 1 : 0)
        .offset(y: isShown || isStill ? 0 : 50)
    }

    private func signIn() {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || password.isEmpty { return fail("error_empty_fields") }
        if status != nil { return }
        focus = nil
        error = nil
        status = tr("login_connecting")
        Task {
            // A wrong password is only known by the site not letting us in for a while: say that it takes long.
            var slow: Task<Void, Never>?
            let result = await app.signIn(name, password) {
                status = tr("login_checking")
                slow = Task {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { status = tr("login_slow") }
                }
            }
            slow?.cancel()
            status = nil
            switch result {
            case .success:
                password = ""
                withAnimation(.easeIn(duration: 0.35)) { isLeaving = true }
                withAnimation(isStill ? nil : .timingCurve(.easeIn, duration: 0.75)) { scene = .login.at(1.2) }
                if !isStill { try? await Task.sleep(for: .seconds(0.75)) }
                await app.signedIn()
            case .wrongPassword: fail("error_invalid_credentials")
            case .network: fail("error_network")
            case .unexpected: fail("error_unknown")
            case .blocked: fail("error_bot_check")
            }
        }
    }

    private func fail(_ key: String) {
        error = tr(key)
        shakes += 1
        UIAccessibility.post(notification: .announcement, argument: tr(key))
    }
}
