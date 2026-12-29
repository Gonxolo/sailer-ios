import Foundation

/// The site's `.rainbow` colours: a hue from the name, in a light or a dark
/// version. Like the site, a person's Horario colours blocks by course and a
/// course's Calendario by type; holidays use its warning look.
public struct EventColors: Sendable {
    public struct Set: Hashable, Sendable {
        public let background: Tint
        public let text: Tint
        public let border: Tint
    }

    private let palette: Palette
    private let byCourse: Bool

    public init(_ palette: Palette, byCourse: Bool) {
        self.palette = palette
        self.byCourse = byCourse
    }

    public func of(_ event: CalendarEvent) -> Set {
        event.kind == CalendarEvent.holiday || !byCourse ? of(kind: event.kind) : colors(event.courseURL ?? event.source ?? event.kind)
    }

    /// The colours of a type's filter.
    public func of(kind: String) -> Set {
        if kind != CalendarEvent.holiday { return colors(kind) }
        return Set(background: palette.warnContainer, text: palette.onWarnContainer, border: palette.warnContainer.mixed(with: palette.onWarnContainer, 0.2))
    }

    private func colors(_ key: String) -> Set {
        let hue = Double(Self.crc32(key) % 360)
        return palette.isDark ? Set(
            background: Tint(hue: hue, saturation: 0.25, lightness: 0.20), text: Tint(hue: hue, saturation: 0.35, lightness: 0.62),
            border: Tint(hue: hue - 10, saturation: 0.25, lightness: 0.28)
        ) : Set(
            background: Tint(hue: hue, saturation: 0.65, lightness: 0.90), text: Tint(hue: hue, saturation: 0.30, lightness: 0.36),
            border: Tint(hue: hue - 10, saturation: 0.35, lightness: 0.78)
        )
    }

    static func crc32(_ text: String) -> UInt32 {
        ~text.utf8.reduce(~UInt32(0)) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
        }
    }
}
