import Foundation
import SwiftSoup

/// Reads a u-cursos.cl page into a `SitePage`. Every section of the site is
/// built from the same few pieces (list tables, details tables, posts, forms,
/// tabs, filters), so this recognizes those pieces rather than each section;
/// only forums, mails, albums, posters and communities have markup of their own.
///
/// It's a port of the Android app's PageParser.kt: when the site changes, both
/// change the same way.
public enum PageParser {

    public struct LoggedOut: Error { public init() {} }

    public static func parse(_ html: String, _ url: String) throws -> SitePage {
        let doc = readHTML(html, url)
        if doc.body()?.has("deslogeado") == true { throw LoggedOut() }
        return PageReader(doc, url).read()
    }

    /// Everyone in the list that `Field.more` or `Pill.people` answers with.
    public static func people(_ html: String, _ url: String) -> [Person] {
        PageReader(readHTML(html, url), url).people()
    }

    /// The star the site answers with after changing one.
    public static func star(_ html: String, _ url: String) -> Star? {
        guard let a = readHTML(html, url).first("a.star"), let target = scriptURL.find(a["href"])?[1] else { return nil }
        return Star(isOn: a.has("on"), url: SiteURL.resolve(url, target))
    }

    /// Posters, also loaded page by page as the list scrolls (`?p=1`).
    public static func posters(_ json: String, _ url: String) -> [Block] {
        (JSON(json)?.array ?? []).map { o in
            // Elements don't keep their document, and read their attributes from it.
            var docs: [Document] = []
            defer { withExtendedLifetime(docs) {} }
            func fragment(_ html: String) -> Element {
                docs.append(readHTML(html, url))
                return docs.last!.body()!
            }
            let author = o["autor"]
            let link = fragment(author?.text("link") ?? "").first("a")
            let date = fragment(o.text("fecha_c"))
            date.delete(".no-movil, .only-excel")
            let image = fragment(o.text("img")).first("img")
            let site = o.text("url")
            return Block.post(Post(
                id: o.text("id"),
                title: text(fragment(o.text("t"))),
                url: SiteURL.resolve(url, "detalle?id=" + o.text("id")),
                person: link.map { a in
                    Person(text(a), avatar: fragment(author?.text("avatar") ?? "").first("img")?.address("src"), url: a.address("href"))
                },
                date: text(date),
                html: image.map { "<img src=\"\((($0.address("data-src")).orNil ?? $0.address("src")).asHTML)\">" } ?? "",
                isUnread: o.text("nuevo") == "1",
                links: site.hasPrefix("http") ? [Link(site.after("://").before("/"), site)] : []
            ))
        }
    }

    // --- Shared with the other readers ---

    /// The id of the post that is a page's title.
    public static let header = "header"
    // The first argument of the site's quickAjax('...') / sendStatus('...') links.
    static let scriptURL = Pattern("(?:quickAjax|sendStatus)\\(\\s*'([^']+)'")
    private static let spaces = Pattern("\\s+")

    static func text(_ e: Element?) -> String {
        guard let e, let text = try? e.text() else { return "" }
        return spaces.replace(text.replacingOccurrences(of: "\u{a0}", with: " "), " ").trimmed
    }

    static func isScript(_ a: Element) -> Bool {
        let href = a["href"]
        return href.isEmpty || href.hasPrefix("javascript:") || href.hasPrefix("#")
    }

    static func tone(_ e: Element?) -> Tone {
        guard let e else { return .none }
        if e.has("ok") { return .ok }
        if e.has("wrong") { return .wrong }
        if e.has("warn") || e.has("warning") { return .warn }
        return e.has("info") ? .info : .none
    }

    /// `e`'s HTML reduced to what `RichText` can show, with absolute addresses.
    static func richHTML(_ e: Element, outer: Bool = false) -> String {
        let doc = readHTML(outer ? e.outer : e.inner, e.getBaseUri())
        // Its elements don't keep it, and read their attributes from it.
        defer { withExtendedLifetime(doc) {} }
        let copy = doc.body()!
        copy.delete(".opciones, .star, a.opcion, .tooltip, .reportar, input, button, select, form")
        for img in copy.all("img") {
            // Decorations next to a name or a link.
            if img.has("icono") || img.has("cargo") || img.has("avatar") { img.delete(); continue }
            // Formulas and diagrams keep their source code in data-src; other images, their address.
            let source = img["src"].contains("_textarea=") ? img.address("src") : img.address("data-src").orNil ?? img.address("src")
            img.set("src", source)
            _ = try? img.removeAttr("class")
        }
        for a in copy.all("a[href]") {
            if isScript(a) { a.dissolve() } else { a.set("href", a.address("href")) }
        }
        // A line per row: there's no room for tables.
        for row in copy.all("tr") {
            for (i, cell) in row.all("td, th").enumerated() where i > 0 { _ = try? cell.prependText("  ·  ") }
            row.add(html: "<br>")
        }
        for e in copy.all("table, thead, tbody, tfoot, tr, td, th") { e.dissolve() }
        return copy.inner
    }

    // .../<institution>/<year>/<semester>/<code>/<section>/, a course's own page.
    private static let courseRoot = Pattern("^https://(?:www\\.)?u-cursos\\.cl/[^/]+/(\\d{4})/(\\d+)/[^/]+/\\d+/?$")

    /// "Otoño 2026", as the site's menu names it; nil if `url` isn't a course's (communities have semester 0).
    static func semester(_ url: String) -> String? {
        guard let found = courseRoot.find(url), let name = ["1": "Otoño", "2": "Primavera", "3": "Verano"][found[2]] else { return nil }
        return name + " " + found[1]
    }

    /// Same as `SitePlace.extractJS`, for pages read here instead of in a web view.
    static func place(_ doc: Document) -> SitePlace {
        let head = doc.first("#navigation-wrapper > .curso h1")?.twin()
        head?.delete("ul, a.menu_curso")
        return SitePlace(
            title: text(head).orNil ?? ((try? doc.title()) ?? "").before(" :: "),
            sections: doc.all("ul.modulos > li > a[href]").map {
                SitePlace.Section(label: text($0), url: $0.address("href"), icon: $0.first("img")?.address("src"), isSelected: $0.parent()?.has("sel") == true)
            },
            actions: doc.all("#menu_curso a[href]").map { SitePlace.Action(label: text($0), url: $0.address("href")) }
        )
    }
}
