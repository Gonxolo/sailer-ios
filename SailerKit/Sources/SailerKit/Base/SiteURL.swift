import Foundation

/// Addresses as text. The site writes some that `URL` rejects or rewrites
/// (`seleccion[]`, spaces), and what one says has to stay as it was written.
public enum SiteURL {

    /// The parts of `https://host:port/path`; what follows a `?` or a `#` is left out.
    struct Parts { let scheme: String, host: String, port: String, path: String }

    private static let absolute = Pattern("^([A-Za-z][A-Za-z0-9+.-]*):")
    private static let whole = Pattern("^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]*)([^?#]*)")

    static func parts(_ url: String) -> Parts? {
        guard let found = whole.find(url) else { return nil }
        // Whoever is before an @ isn't the host.
        let place = found[2].afterLast("@")
        return Parts(scheme: found[1].lowercased(), host: place.before(":").lowercased(), port: place.after(":", missing: ""), path: found[3])
    }

    public static func host(_ url: String) -> String? { parts(url)?.host.orNil }
    public static func scheme(_ url: String) -> String? { absolute.find(url)?[1].lowercased() }

    /// The value of `name` in the address's query.
    public static func query(_ url: String, _ name: String) -> String? {
        for pair in url.before("#").after("?", missing: "").components(separatedBy: "&") where pair.before("=") == name {
            return pair.after("=", missing: "").removingPercentEncoding
        }
        return nil
    }

    public static func adding(_ url: String, _ fields: [(String, String)]) -> String {
        let bare = url.before("#")
        return bare + (bare.contains("?") ? "&" : "?") + fields.map { "\($0.0)=\(SiteEncoding.encode($0.1))" }.joined(separator: "&")
    }

    /// Where `href` leads from the page at `base` (RFC 3986, 5.2).
    public static func resolve(_ base: String, _ href: String) -> String {
        let href = href.trimmed
        if absolute.isIn(href) { return href }
        guard let from = whole.find(base) else { return "" }
        let origin = from[1] + "://" + from[2]
        if href.isEmpty { return base.before("#") }
        if href.hasPrefix("//") { return from[1] + ":" + href }
        if href.hasPrefix("#") { return base.before("#") + href }
        let path = from[3].isEmpty ? "/" : from[3]
        if href.hasPrefix("?") { return origin + path + href }
        let end = href.firstIndex { $0 == "?" || $0 == "#" } ?? href.endIndex
        let target = href.hasPrefix("/") ? String(href[..<end]) : path.beforeLast("/") + "/" + String(href[..<end])
        return origin + clean(target) + String(href[end...])
    }

    /// Without its "." and "..".
    private static func clean(_ path: String) -> String {
        var result: [Substring] = []
        let segments = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        for (i, segment) in segments.enumerated() {
            let isLast = i == segments.count - 1
            if segment == ".." { _ = result.popLast() } else if segment != "." { result.append(segment); continue }
            if isLast { result.append("") }
        }
        return "/" + result.joined(separator: "/")
    }

    /// The `URL` to ask for: with what isn't allowed in one escaped.
    public static func url(_ text: String) -> URL? {
        var out = ""
        for byte in text.utf8 {
            let c = Character(UnicodeScalar(byte))
            if byte > 32, byte < 127, !"\"<>\\^`{|}".contains(c) { out.append(c) } else { out += String(format: "%%%02X", byte) }
        }
        return URL(string: out)
    }
}
