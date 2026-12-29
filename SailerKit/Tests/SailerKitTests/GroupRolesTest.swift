import XCTest
@testable import SailerKit

final class GroupRolesTest: XCTestCase {

    private func row(_ id: String, _ name: String, _ role: String) -> String {
        #"""
<tr><td>1</td><td class="objetoflex"><div class="cargo cargo-\#(role)"><img alt="\#(name)" class="logo avatar" src="https://static.u-cursos.cl/images/siglas/A.svg"></div>
           <div><h1><a href="https://www.u-cursos.cl/usuario/\#(id)/">\#(name)</a></h1><h2></h2></div></td></tr>
"""#
    }

    func testRoleComesFromTheUsersRow() throws {
        let page = try PageParser.parse(
            #"""
<html><body class="logeado"><div id="body" class="ucursos integrantes focus"><table><thead><tr><th class="number">Nº</th><th class="responsive-main">Integrante</th></tr></thead><tbody>
               \#(row("0a", "Ana", "integrante"))\#(row("0b", "Beto", "ayudante"))</tbody></table></div></body></html>
"""#,
            "https://www.u-cursos.cl/ingenieria/2026/2/XX1001/1/grupos/1/8/integrantes/"
        )
        func icon(_ id: String) -> String? { GroupRoles.icon(in: page, user: "https://www.u-cursos.cl/usuario/\(id)/datos_usuario/") }
        XCTAssertEqual("https://static.u-cursos.cl/images/cargos/integrante.svg", icon("0a"))
        XCTAssertEqual("https://static.u-cursos.cl/images/cargos/ayudante.svg", icon("0b"))
        XCTAssertNil(icon("0c"))
    }
}
