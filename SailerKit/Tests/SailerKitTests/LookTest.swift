import XCTest
@testable import SailerKit

final class LookTest: XCTestCase {
    private let all = AppTheme.allCases.flatMap { theme in [false, true].map { (theme, $0, Palette.of(theme, isDark: $0)) } }

    func testEachModeIsWhatItSays() {
        for (theme, isDark, palette) in all { XCTAssertEqual(isDark, palette.isDark, "\(theme)") }
    }

    func testTextsCanBeRead() {
        for (theme, isDark, p) in all {
            let texts = [
                "text": (p.onSurface, p.background), "text on cards": (p.onSurface, p.surface), "warning": (p.onWarnContainer, p.warnContainer),
                "right": (p.ok, p.background), "wrong": (p.wrong, p.background),
            ]
            for (name, (text, background)) in texts { XCTAssertGreaterThan(contrast(text, background), 3, "\(name) in \(theme), \(isDark ? "dark" : "light")") }
        }
    }

    private func contrast(_ a: Tint, _ b: Tint) -> Double {
        let (x, y) = (a.luminance, b.luminance)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testTheSeaIsNeverRed() {
        for (theme, _, p) in all { XCTAssertFalse(p.sea.red > p.sea.blue && p.sea.red > p.sea.green, "\(theme)") }
    }

    func testEventsKeepTheColourOfTheirName() {
        // The usual check value of CRC-32.
        XCTAssertEqual(0xCBF4_3926, EventColors.crc32("123456789"))
        XCTAssertEqual("#FF0000", Tint(hue: 0, saturation: 1, lightness: 0.5).hex)
        XCTAssertEqual("#80407F", Tint(hue: 301, saturation: 0.333, lightness: 0.376).hex)
    }
}
