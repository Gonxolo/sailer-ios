import XCTest
@testable import SailerKit

final class RichTextTest: XCTestCase {
    func testParagraphsListsAndQuotes() {
        let text = RichText("<p>Hola  <b>a\ntodos</b><br>Chao </p><ol><li>Uno</li><li>Dos<ul><li>Tres</li></ul></li></ol><blockquote><p>Cita</p></blockquote>")
        XCTAssertEqual([
            .paragraph([.text("Hola ", .init()), .text("a todos", .init(isBold: true)), .text("\nChao", .init())]),
            .entry([.text("Uno", .init())], mark: "1.", depth: 0), .entry([.text("Dos", .init())], mark: "2.", depth: 0),
            .entry([.text("Tres", .init())], mark: "•", depth: 1), .quote([.text("Cita", .init())]),
        ], text.parts)
        XCTAssertEqual("Hola a todos\nChao\nUno\nDos\nTres\nCita", text.plainText)
    }

    func testFormulasStayInTheLineAndImagesDoNot() {
        let formula = "https://www.u-cursos.cl/x/foro/?_textarea=latex&md5=ab.svg"
        let text = RichText("Sea <img src=\"\(formula)\" alt=\"x^2\"> <a href=\"https://a.cl/\">fin<img src=\"https://a.cl/f.jpg\"></a>")
        XCTAssertEqual([
            .paragraph([.text("Sea ", .init()), .formula(formula, alt: "x^2"), .text(" ", .init()), .text("fin", .init(link: "https://a.cl/"))]),
            .image("https://a.cl/f.jpg", link: "https://a.cl/"),
        ], text.parts)
        XCTAssertEqual("Sea x^2 fin", text.plainText)
    }

    func testOnlySimpleTextsAreEdited() {
        XCTAssertTrue(RichInput.canEdit("<p>Hola <b>a</b> <a href='x'>b</a><br></p>"))
        for html in ["<ul><li>a</li></ul>", "<p style='color:red'>a</p>", "<img src='a'>"] { XCTAssertFalse(RichInput.canEdit(html), html) }
    }

    func testWhatIsEditedComesBackTheSame() {
        let html = "Hola <b>a &amp; b</b><br><a href=\"https://a.cl/?x=1&amp;y=2\">aquí</a> <b><i>x</i></b>"
        XCTAssertEqual(html, RichInput.html(RichInput.pieces(html)))
        XCTAssertEqual("Uno<br>Dos", RichInput.html(RichInput.pieces("<p>Uno</p><p>Dos</p>")))
        XCTAssertEqual("1 &lt; 2", RichInput.html([.init("1 < 2")]))
    }
}
