import XCTest
@testable import SailerKit

final class SiteMenuTest: XCTestCase {

    func testScheduleHangsFromTheProfile() throws {
        func schedule(_ href: String) -> String? { SiteMenu.User(name: "Ana", href: href).schedule }
        XCTAssertEqual("https://www.u-cursos.cl/usuario/0a1b/horario/", schedule("https://www.u-cursos.cl/usuario/0a1b/datos_usuario/"))
        XCTAssertEqual("https://www.u-cursos.cl/usuario/0a1b/horario/", schedule("https://www.u-cursos.cl/usuario/0a1b/"))
        XCTAssertNil(schedule("https://www.u-cursos.cl/"))
    }

    func testReadsBubblesNewsAndGroups() throws {
        let menu = SiteMenu(
            #"""
{"actions":[],"sections":[{"id":"cursos","title":"Primavera 2026","rows":[
                {"label":"Sistemas Digitales","sub":"EL3102-1","badge":"2","open":true,"news":[{"label":"Foro","badge":"2"}],
                 "groups":[{"label":"Grupo 8","sub":"Control 2"}]}]},
                {"id":"instituciones","title":"Instituciones","rows":[{"label":"Universidad de Chile","badge":"+99","open":false}]}]}
"""#
        )!
        let course = menu.sections[0].rows.single
        XCTAssertEqual("2", course.badge)
        XCTAssertEqual(["Foro 2"], course.news.map { "\($0.label) \($0.badge)" })
        XCTAssertEqual(["Grupo 8 Control 2"], course.groups.map { "\($0.label) \($0.sub)" })

        let toggled = menu.togglingNews("cursos")
        XCTAssertEqual(false, toggled.sections[0].rows.single.isOpen)
        XCTAssertEqual(menu.sections[1], toggled.sections[1])
    }

    /// What the last version cached, before there were bubbles.
    func testReadsAMenuWithoutBubbles() throws {
        let row = SiteMenu(#"{"actions":[],"sections":[{"title":"Comunidades","rows":[{"label":"Audio FCFM"}]}]}"#)!.sections[0].rows[0]
        XCTAssertEqual("", row.badge)
        XCTAssertEqual([], row.news + row.groups)
    }
}
