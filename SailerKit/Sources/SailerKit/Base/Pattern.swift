import Foundation

/// A regular expression, with the few operations Sailer needs.
struct Pattern: @unchecked Sendable {
    private let regex: NSRegularExpression

    /// `pattern` is always a constant: a wrong one is a mistake in the code.
    init(_ pattern: String, _ options: NSRegularExpression.Options = []) {
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    /// The groups of the first match: 0 is all of it, and those that didn't take part are empty.
    func find(_ text: String) -> [String]? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map { Self.groups($0, text) }
    }

    func findAll(_ text: String) -> [[String]] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { Self.groups($0, text) }
    }

    func isIn(_ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Whether it matches the whole of `text`.
    func matches(_ text: String) -> Bool {
        let all = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: .anchored, range: all)?.range == all
    }

    func replace(_ text: String, _ with: ([String]) -> String) -> String {
        var result = ""
        var at = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += text[at..<range.lowerBound]
            result += with(Self.groups(match, text))
            at = range.upperBound
        }
        return result + text[at...]
    }

    func replace(_ text: String, _ with: String) -> String { replace(text) { _ in with } }

    private static func groups(_ match: NSTextCheckingResult, _ text: String) -> [String] {
        (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What comes before the first `mark`, or everything without one.
    func before(_ mark: String) -> String { range(of: mark).map { String(self[..<$0.lowerBound]) } ?? self }
    func beforeLast(_ mark: String) -> String { range(of: mark, options: .backwards).map { String(self[..<$0.lowerBound]) } ?? self }

    /// What comes after the first `mark`, or `missing` (everything, if not given) without one.
    func after(_ mark: String, missing: String? = nil) -> String { range(of: mark).map { String(self[$0.upperBound...]) } ?? missing ?? self }
    func afterLast(_ mark: String, missing: String? = nil) -> String {
        range(of: mark, options: .backwards).map { String(self[$0.upperBound...]) } ?? missing ?? self
    }

    func without(prefix: String) -> String { hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self }
    func without(suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }

    /// The text without the slashes at its end.
    var withoutTrailingSlash: String {
        var text = self[...]
        while text.hasSuffix("/") { text = text.dropLast() }
        return String(text)
    }

    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// Nil when there's nothing in it.
    var orNil: String? { isEmpty ? nil : self }

    /// Lowercase and without accents, to search in.
    var plain: String {
        folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es")).lowercased()
    }

    var asHTML: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

extension Array where Element == String {
    func joinedFilled(_ separator: String) -> String { filter { !$0.isEmpty }.joined(separator: separator) }
}

public extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
