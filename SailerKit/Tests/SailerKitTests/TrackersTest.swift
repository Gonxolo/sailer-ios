import XCTest
@testable import SailerKit

final class TrackersTest: XCTestCase {
    /// WebKit's rules aren't here to be asked, but their expressions are ones anything understands.
    private func isBlocked(_ url: String) -> Bool { Trackers.filters(allowsPresence: false).contains { Pattern($0).isIn(url) } }

    func testRulesAreWhatWebKitTakes() throws {
        let rules = try XCTUnwrap(JSON(Trackers.rules(allowsPresence: false))?.array)
        XCTAssertEqual(Trackers.hosts.count + 1, rules.count)
        XCTAssertEqual(Trackers.hosts.count, JSON(Trackers.rules(allowsPresence: true))?.array?.count)
        for rule in rules {
            XCTAssertEqual("block", rule["action"]?.text("type"))
            // No alternatives, and everything in ASCII.
            let filter = try XCTUnwrap(rule["trigger"]?.text("url-filter"))
            XCTAssertFalse(filter.contains("|") || filter.contains { !$0.isASCII }, filter)
        }
    }

    func testTrackersAreBlocked() throws {
        [
            "https://www.googletagmanager.com/gtag/js?id=G-1",
            "https://www.google-analytics.com/g/collect?v=2&dl=https%3A%2F%2Fwww.u-cursos.cl%2F&x={y}|z",
            "https://region1.analytics.google.com/g/collect",
            "https://stats.g.doubleclick.net/g/collect",
            "https://fonts.googleapis.com/css2?family=Open+Sans:wght@400|Lato",
            "https://fonts.gstatic.com/s/a.woff2",
            "https://proxy.ucampus.cl:51102/socket.io/?EIO=4&transport=polling",
        ].forEach { XCTAssertTrue(isBlocked($0), $0) }
    }

    func testTheSiteIsNot() throws {
        [
            "https://www.u-cursos.cl/d/js/jquery.javascript_v34773.js",
            "https://static.u-cursos.cl/images/cargos/alumno.svg",
            "https://ucampus.uchile.cl/d/r/usuario/a.jpg",
            "https://proxy.ucampus.cl/x",
            "https://challenges.cloudflare.com/turnstile/v0/api.js",
            "https://www.google.com/jsapi",
            "https://notgoogle-analytics.com/",
            "https://www.u-cursos.cl/?u=https://www.google-analytics.com/",
            "about:blank", "data:text/html,x", "",
        ].forEach { XCTAssertFalse(isBlocked($0), $0) }
    }
}
