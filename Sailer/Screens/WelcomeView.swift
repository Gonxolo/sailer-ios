import SailerKit
import SwiftUI

/// The first time Sailer is opened: choose the language, then the theme, with the
/// boat sailing from one to the other and on to the sign-in.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var isOnThemes = false
    @State private var hasArrived = false
    @State private var isLeaving = false
    @State private var scene = SeaView.Scene(water: 190, boatX: -0.25, boatSize: 100, sky: 0)

    private static let languages = SeaView.Scene(water: 190, boatX: 0.5, boatSize: 100, sky: 1)
    private static let themes = SeaView.Scene(water: 92, boatX: 0.5, boatSize: 46, sky: 0)

    var body: some View {
        @Bindable var settings = settings
        ZStack {
            Color(palette.background).ignoresSafeArea()
            SeaView(scene: scene)
            if isOnThemes {
                themePage(theme: $settings.theme, mode: $settings.mode).transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                languagePage(language: $settings.language).transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear {
            sail(to: Self.languages, seconds: 1.9, .easeOut)
            withAnimation(.spring(duration: 0.7, bounce: 0.35)) { hasArrived = true }
        }
    }

    private func sail(to next: SeaView.Scene, seconds: Double, _ curve: UnitCurve = .easeInOut) {
        withAnimation(isStill ? nil : .timingCurve(curve, duration: seconds)) { scene = next }
    }

    private func languagePage(language: Binding<AppSettings.Language>) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 1) {
                ForEach(Array("Sailer".enumerated()), id: \.offset) { i, letter in
                    Text(String(letter)).font(.system(size: 52, weight: .heavy, design: .rounded))
                        .opacity(hasArrived ? 1 : 0)
                        .offset(y: hasArrived || isStill ? 0 : -120)
                        .rotationEffect(.degrees(hasArrived || isStill ? 0 : i % 2 == 0 ? -35 : 35))
                        .animation(isStill ? nil : .spring(duration: 0.65, bounce: 0.45).delay(0.5 + Double(i) * 0.08), value: hasArrived)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sailer")
            .accessibilityAddTraits(.isHeader)
            Text(tr("welcome_subtitle")).font(.headline).foregroundStyle(Color(palette.accentText)).padding(.bottom, 24)
            Text(tr("welcome_language")).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted))
            ForEach(AppSettings.Language.allCases) { it in
                Button { language.wrappedValue = it } label: {
                    HStack {
                        if it == language.wrappedValue { Image(systemName: "checkmark") }
                        Text(it.title)
                    }
                }
                .buttonStyle(ChoiceButton(isChosen: it == language.wrappedValue))
                .accessibilityAddTraits(it == language.wrappedValue ? .isSelected : [])
            }
            Spacer(minLength: 120)
            Button(tr("welcome_next")) {
                sail(to: Self.themes, seconds: 1)
                withAnimation(.spring(duration: 0.6)) { isOnThemes = true }
            }
            .buttonStyle(FilledButton())
        }
        .padding(.horizontal, 24).padding(.top, 48).padding(.bottom, 16)
        .frame(maxWidth: 480)
        .sensoryFeedback(.selection, trigger: language.wrappedValue)
    }

    private func themePage(theme: Binding<AppTheme>, mode: Binding<ThemeMode>) -> some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    sail(to: Self.languages, seconds: 1)
                    withAnimation(.spring(duration: 0.6)) { isOnThemes = false }
                } label: { Image(systemName: "chevron.left").font(.title3.weight(.semibold)) }
                    .tappable()
                    .accessibilityLabel(tr("scanner_back"))
                Text(tr("welcome_theme")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.horizontal, 8)
            ThemePicker(theme: theme, mode: mode)
            Button(tr("welcome_next")) { leave() }.buttonStyle(FilledButton()).padding(.horizontal, 24).padding(.top, 60)
        }
        .padding(.bottom, 16)
        .opacity(isLeaving ? 0 : 1)
        .offset(y: isLeaving ? -60 : 0)
    }

    /// Off the right edge; the sign-in brings the boat back in from the left, on the same water.
    private func leave() {
        if isLeaving { return }
        withAnimation(.easeIn(duration: 0.42)) { isLeaving = true }
        sail(to: .login.at(1.2), seconds: 1, .easeIn)
        Task {
            if !isStill { try? await Task.sleep(for: .seconds(1)) }
            app.welcomed()
        }
    }
}

extension AppSettings.Language {
    @MainActor var title: String {
        switch self {
        case .es: "Español"
        case .en: "English"
        case .auto: tr("option_auto_language")
        }
    }
}
