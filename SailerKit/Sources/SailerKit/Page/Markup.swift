import Foundation

import SwiftSoup

/// SwiftSoup without its errors: a selector is always a constant, and the
/// tests go through all of them.
extension Element {
    func all(_ selector: String) -> [Element] {
        do { return try select(selector).array() } catch {
            assertionFailure("\(selector): \(error)")
            return []
        }
    }

    func first(_ selector: String) -> Element? { all(selector).first }
    func fits(_ selector: String) -> Bool { (try? iS(selector)) ?? false }
    func has(_ name: String) -> Bool { hasClass(name) }

    subscript(_ name: String) -> String { (try? attr(name)) ?? "" }
    func set(_ name: String, _ value: String) { _ = try? attr(name, value) }

    /// The address in the attribute `name`, absolute; empty if there's none.
    func address(_ name: String) -> String { hasAttr(name) ? SiteURL.resolve(getBaseUri(), self[name]) : "" }

    var kids: [Element] { children().array() }
    var tag: String { tagName() }
    var ancestors: [Element] { parents().array() }
    var inner: String { getChildNodes().map(Self.write).joined() }
    var outer: String { Self.write(self) }

    private static let withoutEnd: Set = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]

    /// SwiftSoup's own writing depends on the document, which elements hold weakly:
    /// without one it adds line breaks between tags, that would end up in the texts.
    private static func write(_ node: Node) -> String {
        if let text = node as? TextNode { return text.getWholeText().asHTML }
        if let data = node as? DataNode { return data.getWholeData() }
        guard let e = node as? Element else { return "" }
        let attributes = (e.getAttributes()?.asList() ?? []).map { " \($0.getKey())=\"\($0.getValue().asHTML)\"" }.joined()
        return "<\(e.tag)\(attributes)>" + (withoutEnd.contains(e.tag) ? "" : "\(e.inner)</\(e.tag)>")
    }

    /// What a script says.
    var script: String { data() }

    var classes: [String] { self["class"].split(whereSeparator: \.isWhitespace).map(String.init) }

    func next() -> Element? { try? nextElementSibling() }

    func nearest(_ selector: String) -> Element? { fits(selector) ? self : ancestors.first { $0.fits(selector) } }

    func delete() { try? remove() }
    func delete(_ selector: String) { all(selector).forEach { $0.delete() } }
    func dissolve() { _ = try? unwrap() }
    func swap(for other: Element) { try? replaceWith(other) }
    func rename(_ tag: String) { _ = try? tagName(tag) }
    func add(html: String) { _ = try? append(html) }

    /// Another one just like this, that can be taken apart; it isn't in the page.
    func twin() -> Element { copy() as! Element }

    func isIn(_ list: [Element]) -> Bool { list.contains { $0 === self } }
}

func makeElement(_ tag: String, class name: String = "", in base: String = "") -> Element {
    let e = try! Element(Tag.valueOf(tag), base)
    if !name.isEmpty { e.set("class", name) }
    return e
}

func readHTML(_ html: String, _ url: String = "") -> Document {
    let doc = (try? SwiftSoup.parse(html, url)) ?? Document(url)
    // Line breaks between tags would end up in the texts.
    doc.outputSettings().prettyPrint(pretty: false)
    return doc
}
