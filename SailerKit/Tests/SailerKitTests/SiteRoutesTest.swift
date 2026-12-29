import XCTest
@testable import SailerKit

final class SiteRoutesTest: XCTestCase {
    private let site = "https://www.u-cursos.cl"

    func testLinksFromOtherApps() {
        XCTAssertEqual(SiteRoutes.fromOutside("http://www.u-cursos.cl/ingenieria/2026/2/AB1000/1/foro/?id=1#2"), "\(site)/ingenieria/2026/2/AB1000/1/foro/?id=1#2")
        XCTAssertEqual(SiteRoutes.fromOutside("HTTPS://WWW.U-Cursos.cl/usuario/0a/horario/"), "\(site)/usuario/0a/horario/")
        XCTAssertEqual(SiteRoutes.fromOutside("https://u-cursos.cl/ingenieria/2/"), "\(site)/ingenieria/2/")
        XCTAssertEqual(SiteRoutes.fromOutside(site), "\(site)/")
        XCTAssertEqual(SiteRoutes.fromOutside("\(site)/login?x=1"), "\(site)/")
        for other in ["https://www.u-cursos.cl.example.com/", "https://www.u-cursos.cl@example.com/", "https://example.com/?u=\(site)/", "javascript:alert(1)", "", "file:///etc/hosts"] {
            XCTAssertNil(SiteRoutes.fromOutside(other), other)
        }
    }

    func testHandedOverToTheApp() throws {
        for link in ["\(site)/ingenieria/2026/2/AB1000/1/foro/?id=1&x=a+b%20c&y=%C3%B1#2", "\(site)/", "\(site)/x/foro/?a[]=1&url=2"] {
            let url = try XCTUnwrap(SiteRoutes.handover(link, scheme: "sailer-debug"))
            XCTAssertEqual(url.scheme, "sailer-debug")
            XCTAssertEqual(SiteRoutes.handedOver(url), link)
        }
        // Any app can open this one.
        for other in ["sailer://open?url=https://example.com/", "sailer://open", "sailer://other?url=\(site)/", "sailer://open?url=javascript:alert(1)"] {
            XCTAssertNil(SiteRoutes.handedOver(try XCTUnwrap(URL(string: other))), other)
        }
    }
}
