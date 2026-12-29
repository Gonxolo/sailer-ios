import Foundation

/// What's inside a compressed file: the site lists it apart (`compress?id=`), each file with its own address.
public enum Archive {
    private static let script = Pattern("quickAjax\\(\\s*'(compress\\?id=\\d+)'")
    // The site has no icon for the types it doesn't know.
    private static let known: Set = [
        "pdf", "png", "jpg", "gif", "txt", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "odt",
        "html", "py", "m", "c", "java", "zip", "rar", "mp4", "mp3",
    ]

    /// Where the list of the file shown at `url` is, if it's a compressed one.
    static func address(_ html: String, _ url: String) -> String? {
        html.contains("compress?id=") ? script.find(html).map { SiteURL.resolve(url, $0[1]) } : nil
    }

    public static func parse(_ html: String, _ url: String) -> [Item] {
        readHTML(html, url).all("li").compactMap { li in
            let link = li.first("a[href]").flatMap { PageParser.isScript($0) ? nil : $0 }
            let size = PageParser.text(li.first("em"))
            let copy = li.twin()
            copy.delete("em")
            let path = (PageParser.text(link).orNil ?? PageParser.text(copy)).withoutTrailingSlash
            if path.isEmpty { return nil }
            let name = path.afterLast("/")
            let address = (link?.address("href")).flatMap { SiteRoutes.isSite($0) ? $0 : nil }
            let kind = name.afterLast(".", missing: "").lowercased()
            let preview = address.map { Preview(url: $0, name: name) }
            return Item(
                title: name, subtitle: [size, path.contains("/") ? path.beforeLast("/") : ""].joinedFilled(" · "),
                icon: "https://www.u-cursos.cl/d/images/mime/\(known.contains(kind) ? kind : "default").svg",
                download: address, preview: preview.flatMap { $0.isPDF || $0.isImage ? $0 : nil }
            )
        }
    }
}

/// An institution's front page (`datos_institucion`) lists its latest news by
/// title only. The news section has the same ones in full, so the rows are
/// completed with who wrote them, when, and how they start.
public enum News {
    private static let link = Pattern("^(.*/novedades_institucion/)o/(\\d+)/?$")

    /// The section with the news that `page` lists, or nil if it isn't a front page with news.
    public static func section(_ page: SitePage) -> String? {
        page.module == "datos_institucion" ? page.blocks.lazy.compactMap { $0.item?.url.flatMap(link.find)?[1] }.first : nil
    }

    /// Whether some of the news in `blocks` still have only a title.
    public static func isIncomplete(_ blocks: [Block]) -> Bool {
        blocks.contains { block in block.item.map { $0.person == nil && $0.url.map(link.matches) == true } ?? false }
    }

    /// `blocks` with their news completed from `section`'s posts; what isn't there stays as it is.
    public static func complete(_ blocks: [Block], from section: [Block]) -> [Block] {
        let posts = Dictionary(section.compactMap(\.post).map { ($0.id, $0) }) { first, _ in first }
        return blocks.map { block in
            guard var item = block.item, let id = item.url.flatMap(link.find)?[2], let post = posts[id] else { return block }
            item.subtitle = preview(post.html)
            item.person = post.person
            item.date = post.date
            item.pills = post.pills
            item.star = post.star
            item.isUnread = post.isUnread
            return .item(item)
        }
    }

    private static func preview(_ html: String) -> String {
        let text = PageParser.text(readHTML(html).body())
        return text.count <= 140 ? text : String(text.prefix(140)).beforeLast(" ") + "…"
    }
}

/// How a conversation's messages hang from each other, in the order they're listed.
public enum Conversation {
    /// For each message, the levels whose line goes on below it: those where
    /// another reply to the same message is still to come. Level 1 answers the
    /// conversation itself.
    public static func openLevels(_ depths: [Int]) -> [Set<Int>] {
        var result = [Set<Int>](repeating: [], count: depths.count)
        var open: Set<Int> = []
        for i in depths.indices.reversed() {
            result[i] = open.filter { $0 <= depths[i] }
            // Seen from above, this one is a reply still to come at its level, and closes the deeper ones.
            open = result[i].union([depths[i]])
        }
        return result
    }

    /// How many messages after `at` answer it, directly or not.
    public static func replies(_ depths: [Int], _ at: Int) -> Int { depths.dropFirst(at + 1).prefix { $0 > depths[at] }.count }
}

/// The LaTeX of a post, which the site serves as an SVG at `?_textarea=latex&md5=...`.
/// It draws them white or black after its own theme, for text of `textSize`.
public enum Formula {
    /// The text size, in the SVG's pixels, that a formula is made for.
    public static let textSize = 16.0

    private static let plain = Pattern("\\b(fill|stroke)=(['\"])#(?:fff|ffffff|000|000000)\\2", .caseInsensitive)

    public static func isFormula(_ url: String) -> Bool { url.contains("_textarea=latex") }

    /// `svg` in the color `hex`; what the formula itself colors stays as it is.
    public static func recolor(_ svg: String, _ hex: String) -> String {
        let painted = plain.replace(svg) { "\($0[1])='\(hex)'" }
        guard let start = painted.range(of: "<svg ") else { return painted }
        return painted.replacingCharacters(in: start, with: "<svg fill='\(hex)' ")
    }
}

/// What has been opened, in order. A list on another screen no longer shows as
/// unread what was opened after it loaded; when it loads again, the site decides
/// (there may be new replies).
public struct Openings: Sendable {
    private var last: [String: Int] = [:]
    public private(set) var count = 0

    public init() {}

    public mutating func add(_ url: String) {
        count += 1
        last[Self.key(url)] = count
    }

    /// Whether `url` was opened after the first `seen` openings.
    public func isAfter(_ url: String, _ seen: Int) -> Bool { (last[Self.key(url)] ?? 0) > seen }

    private static let message = Pattern("[?&](id_mensaje=\\d+)")

    // The same message has different addresses depending on the list.
    private static func key(_ url: String) -> String { message.find(url).map { url.before("?") + "?" + $0[1] } ?? url.before("#") }
}
