import XCTest
@testable import SailerKit

final class OpeningsTest: XCTestCase {
    private let forum = "https://www.u-cursos.cl/x/foro/"

    func testOpenedElsewhereUntilTheListLoadsAgain() throws {
        var openings = Openings()
        let loaded = openings.count
        openings.add("\(forum)?id_tema=4&id_mensaje=12")
        XCTAssertTrue(openings.isAfter("\(forum)?id_mensaje=12", loaded))
        XCTAssertFalse(openings.isAfter("\(forum)?id_mensaje=123", loaded))
        XCTAssertFalse(openings.isAfter("\(forum)?id_mensaje=12", openings.count))
    }
}
