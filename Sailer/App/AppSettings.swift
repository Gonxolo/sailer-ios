import SailerKit
import SwiftUI

/// What the user chose. It's kept when they sign out.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()

    enum Language: String, CaseIterable, Identifiable {
        case es, en, auto
        var id: String { rawValue }
    }

    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    var mode: ThemeMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    var language: Language { didSet { defaults.set(language.rawValue, forKey: "language") } }
    var isWelcomed: Bool { didSet { defaults.set(isWelcomed, forKey: "welcomed") } }
    /// The language last kept as the account's default on the site.
    @ObservationIgnored var siteDefaultLanguage: String? {
        get { defaults.string(forKey: "site_default_language") }
        set { defaults.set(newValue, forKey: "site_default_language") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        theme = defaults.string(forKey: "theme").flatMap(AppTheme.init) ?? .ralsei
        mode = defaults.string(forKey: "mode").flatMap(ThemeMode.init) ?? .dark
        language = defaults.string(forKey: "language").flatMap(Language.init) ?? .auto
        isWelcomed = defaults.bool(forKey: "welcomed")
    }

    /// "es" or "en".
    var languageCode: String {
        language == .auto ? Bundle.preferredLocalizations(from: ["es", "en"], forPreferences: Locale.preferredLanguages).first ?? "es" : language.rawValue
    }

    var locale: Locale { Locale(identifier: languageCode == "es" ? "es_CL" : "en") }

    /// Changes the icon on the home screen to the theme's. iOS says so in a message of its own.
    func updateIcon() {
        let name: String? = theme == .ralsei ? nil : "AppIcon-" + theme.rawValue
        guard UIApplication.shared.supportsAlternateIcons, UIApplication.shared.alternateIconName != name else { return }
        UIApplication.shared.setAlternateIconName(name)
    }
}

@MainActor
extension ThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .auto: nil
        }
    }

    var title: String {
        switch self {
        case .light: tr("mode_light")
        case .dark: tr("mode_dark")
        case .auto: tr("mode_auto_short")
        }
    }
}

@MainActor
extension AppTheme {
    var title: String { tr("theme_" + rawValue) }
    var about: String { tr("theme_\(rawValue)_about") }
}

/// The app's text for `key`, in the language chosen in it.
@MainActor
func tr(_ key: String, _ arguments: CVarArg...) -> String { Texts.text(key, arguments) }

/// The same, for the texts that depend on how many there are.
@MainActor
func tr(_ key: String, count: Int) -> String { Texts.text(key + (count == 1 ? "_one" : "_other"), [count]) }

@MainActor
enum Texts {
    private static var bundles: [String: Bundle] = [:]

    static func text(_ key: String, _ arguments: [CVarArg]) -> String {
        let code = AppSettings.shared.languageCode
        let bundle = bundles[code] ?? Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        bundles[code] = bundle
        let text = bundle.localizedString(forKey: key, value: nil, table: nil)
        return arguments.isEmpty ? text : String(format: text, locale: AppSettings.shared.locale, arguments: arguments)
    }

    static var dates: DateTexts { DateTexts(AppSettings.shared.locale, dayPattern: text("calendar_day_pattern", [])) }
}
