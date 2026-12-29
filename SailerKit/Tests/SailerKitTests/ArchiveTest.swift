import XCTest
@testable import SailerKit

final class ArchiveTest: XCTestCase {
    private let section = "https://www.u-cursos.cl/x/material_docente/"

    func testFindsTheList() throws {
        let html = #"<script> quickAjax( 'compress?id=12', function( t ) {} ); </script>"#
        XCTAssertEqual("\(section)compress?id=12", Archive.address(html, "\(section)detalle?id=12"))
        XCTAssertNil(Archive.address("<p>compress?id=12</p>", "\(section)detalle?id=12"))
    }

    func testListsFiles() throws {
        let files = Archive.parse(
            #"""
<table><tr><th>Contenido</th><td><ul>
            <li><a href="\#(section)bajar?id=12&lsar=1&file=0" class="file png">a/b/lines.PNG</a> <em>59 kb</em></li>
            <li><a href="\#(section)bajar?id=12&lsar=1&file=1" class="file pdf">Pauta.pdf</a> <em>1 mb</em></li>
            <li><a href="\#(section)bajar?id=12&lsar=1&file=2">notas.ipynb</a></li>
            <li>vacía/</li></ul></td></tr></table>
"""#, "\(section)compress?id=12"
        )
        XCTAssertEqual(["lines.PNG", "Pauta.pdf", "notas.ipynb", "vacía"], files.map { $0.title })
        XCTAssertEqual("59 kb · a/b", files[0].subtitle)
        XCTAssertEqual([true, false, nil, nil], files.map { $0.preview?.isImage })
        XCTAssertEqual("\(section)bajar?id=12&lsar=1&file=1", files[1].download)
        XCTAssertEqual("https://www.u-cursos.cl/d/images/mime/default.svg", files[2].icon)
        XCTAssertNil(files[3].download)
    }
}
