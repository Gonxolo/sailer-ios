import Foundation
import SwiftSoup

/// The site's HTML as paragraphs to be drawn: what's left of it after `PageParser.richHTML`.
public struct RichText: Hashable, Sendable {
    public struct Style: Hashable, Sendable {
        public var isBold = false
        public var isItalic = false
        public var isUnderlined = false
        public var isStruck = false
        public var isCode = false
        /// Compared to the text around it.
        public var scale = 1.0
        public var link: String?

        public init(isBold: Bool = false, isItalic: Bool = false, isUnderlined: Bool = false, link: String? = nil) {
            self.isBold = isBold
            self.isItalic = isItalic
            self.isUnderlined = isUnderlined
            self.link = link
        }
    }

    public enum Run: Hashable, Sendable {
        case text(String, Style)
        /// A formula, in the line; `alt` is its LaTeX.
        case formula(String, alt: String)
    }

    public enum Part: Hashable, Sendable {
        case paragraph([Run])
        /// An entry of a list, `depth` lists deep, with its bullet or its number.
        case entry([Run], mark: String, depth: Int)
        case quote([Run])
        case code(String)
        case image(String, link: String?)
    }

    public private(set) var parts: [Part] = []
    private var runs: [Run] = []
    private var kind = Kind.plain

    private enum Kind: Hashable { case plain, quote, entry(mark: String, depth: Int) }

    public init(_ html: String) {
        let doc = readHTML(html)
        defer { withExtendedLifetime(doc) {} }
        guard let body = doc.body() else { return }
        read(body, Style(), 0)
        flush()
    }

    /// Everything it says, without formatting.
    public var plainText: String {
        parts.map { part in
            switch part {
            case .paragraph(let runs), .quote(let runs), .entry(let runs, _, _): Self.text(runs)
            case .code(let text): text
            case .image: ""
            }
        }.joinedFilled("\n")
    }

    private static func text(_ runs: [Run]) -> String {
        runs.map { run in
            switch run {
            case .text(let text, _): text
            case .formula(_, let alt): alt
            }
        }.joined()
    }

    // --- Reading ---

    private static let headings = ["h1": 1.35, "h2": 1.2, "h3": 1.1, "h4": 1.0, "h5": 1.0, "h6": 1.0]
    private static let blocks: Set = ["p", "div", "section", "article", "dl", "dt", "dd", "li", "center", "address", "figure", "figcaption", "hr"]

    private mutating func read(_ parent: Element, _ style: Style, _ depth: Int) {
        var number = 0
        for node in parent.getChildNodes() {
            if let text = node as? TextNode { add(text.getWholeText(), style); continue }
            guard let e = node as? Element else { continue }
            var inner = style
            switch e.tag {
            case "br": breakLine(style)
            case "b", "strong": inner.isBold = true; read(e, inner, depth)
            case "i", "em", "cite": inner.isItalic = true; read(e, inner, depth)
            case "u", "ins": inner.isUnderlined = true; read(e, inner, depth)
            case "s", "del", "strike": inner.isStruck = true; read(e, inner, depth)
            case "code", "tt", "kbd": inner.isCode = true; read(e, inner, depth)
            case "small", "sub", "sup": inner.scale *= 0.85; read(e, inner, depth)
            case "a": inner.link = e["href"].orNil ?? style.link; read(e, inner, depth)
            case "img": image(e, style)
            case "pre":
                flush()
                let text = e.wholeText.trimmingCharacters(in: .newlines)
                if !text.trimmed.isEmpty { parts.append(.code(text)) }
            case "ul", "ol":
                flush()
                number = 0
                for li in e.kids {
                    number += 1
                    kind = .entry(mark: e.tag == "ol" ? "\(number)." : "•", depth: depth)
                    read(li, style, depth + 1)
                    flush()
                }
            case "blockquote":
                flush()
                kind = .quote
                read(e, style, depth)
                flush()
            case "script", "style": break
            case let tag where Self.headings[tag] != nil:
                flush()
                inner.isBold = true
                inner.scale = Self.headings[tag]!
                read(e, inner, depth)
                flush()
            case let tag where Self.blocks.contains(tag):
                // A paragraph that starts an entry of a list or a quote is still that.
                if !runs.isEmpty { flush(keeping: true) }
                read(e, style, depth)
                flush(keeping: true)
            default: read(e, style, depth)
            }
        }
    }

    private static let space = Pattern("[ \t\r\n\u{c}]+")

    private mutating func add(_ raw: String, _ style: Style) {
        var text = Self.space.replace(raw, " ")
        if text.hasPrefix(" "), endsInSpace { text.removeFirst() }
        if text.isEmpty { return }
        if case .text(let before, style)? = runs.last { runs[runs.count - 1] = .text(before + text, style) } else { runs.append(.text(text, style)) }
    }

    private var endsInSpace: Bool {
        switch runs.last {
        case nil: true
        case .text(let text, _): text.last == " " || text.last == "\n"
        case .formula: false
        }
    }

    private mutating func breakLine(_ style: Style) {
        if case .text(let before, style)? = runs.last { runs[runs.count - 1] = .text(before + "\n", style) } else if !runs.isEmpty { runs.append(.text("\n", style)) }
    }

    private mutating func image(_ e: Element, _ style: Style) {
        let source = e["src"]
        if source.isEmpty { return }
        if Formula.isFormula(source) { runs.append(.formula(source, alt: e["alt"])); return }
        flush(keeping: true)
        parts.append(.image(source, link: style.link))
    }

    private mutating func flush(keeping: Bool = false) {
        // No spaces or empty lines at the edges.
        while case .text(let text, let style)? = runs.last, text.last?.isWhitespace != false {
            let rest = String(text.reversed().drop(while: \.isWhitespace).reversed())
            if rest.isEmpty { runs.removeLast() } else { runs[runs.count - 1] = .text(rest, style) }
        }
        while case .text(let text, let style)? = runs.first, text.first?.isWhitespace != false {
            let rest = String(text.drop(while: \.isWhitespace))
            if rest.isEmpty { runs.removeFirst() } else { runs[0] = .text(rest, style) }
        }
        if !runs.isEmpty {
            switch kind {
            case .plain: parts.append(.paragraph(runs))
            case .quote: parts.append(.quote(runs))
            case .entry(let mark, let depth):
                parts.append(.entry(runs, mark: mark, depth: depth))
                // The rest of the entry goes under its text.
                kind = .entry(mark: "", depth: depth)
            }
        }
        runs = []
        if !keeping { kind = .plain }
    }
}

extension Element {
    fileprivate var wholeText: String {
        getChildNodes().map { ($0 as? TextNode)?.getWholeText() ?? ($0 as? Element).map { $0.tag == "br" ? "\n" : $0.wholeText } ?? "" }.joined()
    }
}

/// The site's rich texts, edited as plain ones: line breaks, links, bold, italics and underlines survive.
public enum RichInput {
    public struct Piece: Hashable, Sendable {
        public var text: String
        public var style: RichText.Style

        public init(_ text: String, _ style: RichText.Style = .init()) {
            self.text = text
            self.style = style
        }
    }

    private static let tag = Pattern("<\\s*/?\\s*([a-zA-Z0-9]+)([^>]*)>")
    private static let editable: Set = ["p", "br", "a", "b", "strong", "i", "em", "u", "span", "div"]

    /// Whether nothing of `html` would be lost: images, lists and formulas are left to the site's editor.
    public static func canEdit(_ html: String) -> Bool {
        tag.findAll(html).allSatisfy { editable.contains($0[1].lowercased()) && !$0[2].contains("style=") }
    }

    /// Whether the app can fill in `form` without losing anything.
    public static func canFill(_ form: SiteForm) -> Bool {
        form.isComplete && !form.fields.contains { if case .text(let it) = $0 { it.kind == .rich && !canEdit(it.value) } else { false } }
    }

    public static func pieces(_ html: String) -> [Piece] {
        var result: [Piece] = []
        for part in RichText(html).parts {
            guard case .paragraph(let runs) = part else { continue }
            if !result.isEmpty { result.append(Piece("\n")) }
            for case .text(let text, let style) in runs { result.append(Piece(text, style)) }
        }
        return result
    }

    public static func html(_ pieces: [Piece]) -> String {
        pieces.map { piece in
            let style = piece.style
            let tags = [style.link.map { "a href=\"\($0.asHTML)\"" }, style.isBold ? "b" : nil, style.isItalic ? "i" : nil, style.isUnderlined ? "u" : nil].compactMap { $0 }
            return tags.map { "<\($0)>" }.joined() + piece.text.asHTML.replacingOccurrences(of: "\n", with: "<br>") + tags.reversed().map { "</\($0.before(" "))>" }.joined()
        }.joined()
    }
}
