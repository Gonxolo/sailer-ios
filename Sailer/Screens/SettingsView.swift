import SailerKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section(tr("settings_category_appearance")) {
                NavigationLink(value: AppModel.Route.themes) { LabeledContent(tr("settings_theme"), value: settings.theme.title) }
                Picker(tr("settings_mode"), selection: $settings.mode) {
                    ForEach(ThemeMode.allCases) { Text($0 == .auto ? tr("mode_auto") : $0.title).tag($0) }
                }
                Picker(tr("settings_language"), selection: $settings.language) {
                    ForEach(AppSettings.Language.allCases) { Text($0.title).tag($0) }
                }
            }
            .listRowBackground(Color(palette.surface))
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(tr("nav_settings"))
        .sailerBar(palette)
        .onChange(of: settings.mode) { app.preferencesChanged() }
        .onChange(of: settings.language) { app.preferencesChanged() }
    }
}

struct ThemesView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @State private var theme = AppSettings.shared.theme
    @State private var mode = AppSettings.shared.mode

    var body: some View {
        let isInUse = theme == settings.theme && mode == settings.mode
        VStack(spacing: 16) {
            ThemePicker(theme: $theme, mode: $mode)
            Button(tr(isInUse ? "theme_in_use" : "theme_use")) {
                withAnimation { (settings.theme, settings.mode) = (theme, mode) }
                app.preferencesChanged()
            }
            .buttonStyle(FilledButton())
            .disabled(isInUse)
            .padding(.horizontal, 24)
        }
        .padding(.vertical, 16)
        .navigationTitle(tr("settings_theme"))
        .sailerBar(palette)
    }
}

/// The version, and the links of the site's footer, which the app hides.
struct AboutView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        Form {
            VStack(spacing: 8) {
                BoatView().frame(width: 96)
                Text("Sailer").font(.title.bold())
                Text(tr("about_version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")).foregroundStyle(Color(palette.onSurfaceMuted))
                Text(tr("about_description")).font(.subheadline).multilineTextAlignment(.center).padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            Section(tr("about_category_site")) {
                link("about_terms", "doc.text", "terms")
                link("about_privacy", "hand.raised", "privacy")
                link("about_accessibility", "accessibility", "a11y")
            }
            .listRowBackground(Color(palette.surface))
            DisclosureGroup(tr("about_licenses")) {
                Text(licenses).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)).textSelection(.enabled)
            }
            .listRowBackground(Color(palette.surface))
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(tr("nav_about"))
        .sailerBar(palette)
    }

    private var licenses: String {
        Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private func link(_ key: String, _ icon: String, _ page: String) -> some View {
        Button { app.openWeb("https://www.u-cursos.cl/m/paginas/" + page) } label: { Label(tr(key), systemImage: icon).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
