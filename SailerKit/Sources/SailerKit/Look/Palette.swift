/// The sets of colours to choose from. Each has a light and a dark version, see `ThemeMode`.
public enum AppTheme: String, CaseIterable, Sendable, Identifiable {
    case ralsei, ucursos
    /// The colours of the webpage.
    case classic
    /// Wes Bos's editor theme.
    case cobalt2

    public var id: String { rawValue }
}

/// Whether the theme is shown light, dark or as the system.
public enum ThemeMode: String, CaseIterable, Sendable, Identifiable {
    case light, dark, auto

    public var id: String { rawValue }
}

/// Every colour of the app. The values are the Android app's, theme by theme.
public struct Palette: Hashable, Sendable {
    public var primary, accent, onAccent, accentText: Tint
    public var background, surface, onSurface, onSurfaceMuted: Tint
    public var divider, stripe, warnContainer, onWarnContainer: Tint
    public var now, ok, wrong, info: Tint
    public var toolbar, onToolbar: Tint
    /// The boat of the logo.
    public var mainsail, jib, hull: Tint

    /// Whether content sits on a dark background: decided by the colours, not by the mode.
    public var isDark: Bool { background.luminance < 0.5 }

    /// The water of the sea: the primary colour, or the blue of `info` where that is red.
    public var sea: Tint { primary.red > primary.blue && primary.red > primary.green ? info : primary }

    public func tone(_ tone: Tone, none: Tint) -> Tint {
        switch tone {
        case .none: none
        case .ok: ok
        case .wrong: wrong
        case .warn: onWarnContainer
        case .info: info
        }
    }

    /// Not `tone`: the colours for text are too alike as areas, more so for whoever
    /// can't tell red from green. The same in every theme.
    public func chart(_ tone: Tone) -> Tint { (isDark ? Self.darkChart : Self.lightChart)[tone]! }

    private static let lightChart: [Tone: Tint] = [.none: Tint(0x9E9E9E), .ok: Tint(0x0E9F6E), .warn: Tint(0xEDA100), .wrong: Tint(0xB3261E), .info: Tint(0x2A78D6)]
    private static let darkChart: [Tone: Tint] = [.none: Tint(0x8A8A8A), .ok: Tint(0x2BB673), .warn: Tint(0xC98500), .wrong: Tint(0xD03B3B), .info: Tint(0x3987E5)]

    public static func of(_ theme: AppTheme, isDark: Bool) -> Palette {
        switch (theme, isDark) {
        case (.ralsei, false): Palette(
            primary: Tint(0x1B9878), accent: Tint(0xFB9DA2), onAccent: Tint(0xFFFFFF),
            accentText: Tint(0xE2556A), background: Tint(0xFFFFFF), surface: Tint(0xFFFFFF),
            onSurface: Tint(0x000000, alpha: 0.871), onSurfaceMuted: Tint(0x000000, alpha: 0.541), divider: Tint(0xE3E3E3),
            stripe: Tint(0x000000, alpha: 0.031), warnContainer: Tint(0xFFF9D5), onWarnContainer: Tint(0x8A6D00),
            now: Tint(0xD31E17), ok: Tint(0x1B7A4B), wrong: Tint(0xC62828),
            info: Tint(0x288075), toolbar: Tint(0x42B379), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xE36F9A), jib: Tint(0x369E80), hull: Tint(0x288075)
        )
        case (.ralsei, true): Palette(
            primary: Tint(0x369E80), accent: Tint(0xE36F9A), onAccent: Tint(0x000000),
            accentText: Tint(0xE36F9A), background: Tint(0x121212), surface: Tint(0x1E1E1E),
            onSurface: Tint(0xFFFFFF), onSurfaceMuted: Tint(0xFFFFFF, alpha: 0.702), divider: Tint(0x333333),
            stripe: Tint(0xFFFFFF, alpha: 0.051), warnContainer: Tint(0x484417), onWarnContainer: Tint(0xD8C766),
            now: Tint(0xD31E17), ok: Tint(0x6FD3A2), wrong: Tint(0xEF9A9A),
            info: Tint(0xA9D3DD), toolbar: Tint(0x369E80), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xE36F9A), jib: Tint(0xFFFFFF), hull: Tint(0x369E80)
        )
        case (.ucursos, false): Palette(
            primary: Tint(0x72C247), accent: Tint(0xC2E269), onAccent: Tint(0x000000),
            accentText: Tint(0x7DBB3E), background: Tint(0xFFFBEB), surface: Tint(0xFDF6DD),
            onSurface: Tint(0x333333), onSurfaceMuted: Tint(0x666666), divider: Tint(0xD5D5D5),
            stripe: Tint(0x000000, alpha: 0.039), warnContainer: Tint(0xFFFADD), onWarnContainer: Tint(0x8A6D3B),
            now: Tint(0xE00000), ok: Tint(0x3C763D), wrong: Tint(0xA94442),
            info: Tint(0x31708F), toolbar: Tint(0xE8512C), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xE82C37), jib: Tint(0x73ADE8), hull: Tint(0x3F7FC0)
        )
        case (.ucursos, true): Palette(
            primary: Tint(0x73ADE8), accent: Tint(0x73ADE8), onAccent: Tint(0x000000),
            accentText: Tint(0x70AEFF), background: Tint(0x222222), surface: Tint(0x2A2A2A),
            onSurface: Tint(0xEBEBEB), onSurfaceMuted: Tint(0x9C9C9C), divider: Tint(0x333333),
            stripe: Tint(0xFFFFFF, alpha: 0.051), warnContainer: Tint(0x484200), onWarnContainer: Tint(0xCAAD7B),
            now: Tint(0xD31E17), ok: Tint(0x7CB67D), wrong: Tint(0xE96462),
            info: Tint(0x61A0BF), toolbar: Tint(0xE82C37), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xE82C37), jib: Tint(0xFFFFFF), hull: Tint(0x73ADE8)
        )
        case (.classic, false): Palette(
            primary: Tint(0xC62828), accent: Tint(0x2F8484), onAccent: Tint(0xFFFFFF),
            accentText: Tint(0x8F6916), background: Tint(0xFFFFFF), surface: Tint(0xF7F7F7),
            onSurface: Tint(0x333333), onSurfaceMuted: Tint(0x666666), divider: Tint(0xD5D5D5),
            stripe: Tint(0x000000, alpha: 0.039), warnContainer: Tint(0xFFFADD), onWarnContainer: Tint(0x8A6D3B),
            now: Tint(0xE00000), ok: Tint(0x3C763D), wrong: Tint(0xA94442),
            info: Tint(0x31708F), toolbar: Tint(0xC62828), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0x649DE8), jib: Tint(0xC62828), hull: Tint(0x9B1F1F)
        )
        case (.classic, true): Palette(
            primary: Tint(0x649DE8), accent: Tint(0x375A7F), onAccent: Tint(0xFFFFFF),
            accentText: Tint(0x649DE8), background: Tint(0x222222), surface: Tint(0x2A2A2A),
            onSurface: Tint(0xEBEBEB), onSurfaceMuted: Tint(0x9C9C9C), divider: Tint(0x333333),
            stripe: Tint(0xFFFFFF, alpha: 0.051), warnContainer: Tint(0x484200), onWarnContainer: Tint(0xCAAD7B),
            now: Tint(0xD31E17), ok: Tint(0x7CB67D), wrong: Tint(0xE96462),
            info: Tint(0x61A0BF), toolbar: Tint(0x200908), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0x649DE8), jib: Tint(0xFFFFFF), hull: Tint(0xC62828)
        )
        case (.cobalt2, false): Palette(
            primary: Tint(0x0050A4), accent: Tint(0xFFC600), onAccent: Tint(0x000000),
            accentText: Tint(0x8A6500), background: Tint(0xFFFFFF), surface: Tint(0xF1F6FA),
            onSurface: Tint(0x122738), onSurfaceMuted: Tint(0x52687A), divider: Tint(0xD3DFE8),
            stripe: Tint(0x000000, alpha: 0.039), warnContainer: Tint(0xFFF4C2), onWarnContainer: Tint(0x7A5D00),
            now: Tint(0xFF0088), ok: Tint(0x1E7D00), wrong: Tint(0xA22929),
            info: Tint(0x0050A4), toolbar: Tint(0x193549), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xFFC600), jib: Tint(0x0088FF), hull: Tint(0x0050A4)
        )
        case (.cobalt2, true): Palette(
            primary: Tint(0x0088FF), accent: Tint(0xFFC600), onAccent: Tint(0x000000),
            accentText: Tint(0xFFC600), background: Tint(0x193549), surface: Tint(0x15232D),
            onSurface: Tint(0xFFFFFF), onSurfaceMuted: Tint(0xAAAAAA), divider: Tint(0x234E6D),
            stripe: Tint(0xFFFFFF, alpha: 0.051), warnContainer: Tint(0x535937), onWarnContainer: Tint(0xFFEE80),
            now: Tint(0xFF628C), ok: Tint(0x3AD900), wrong: Tint(0xFF628C),
            info: Tint(0x9EFFFF), toolbar: Tint(0x122738), onToolbar: Tint(0xFFFFFF),
            mainsail: Tint(0xFFC600), jib: Tint(0xFFFFFF), hull: Tint(0x0088FF)
        )
        }
    }
}
