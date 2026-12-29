import Foundation

/// Reads JSON without a type for each answer of the site: whatever isn't there is nil or empty.
struct JSON {
    let value: Any

    init?(_ text: String) {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed) else { return nil }
        self.value = value
    }

    private init(value: Any) { self.value = value }

    subscript(_ key: String) -> JSON? {
        guard let found = (value as? [String: Any])?[key], !(found is NSNull) else { return nil }
        return JSON(value: found)
    }

    var array: [JSON]? { (value as? [Any])?.map(JSON.init(value:)) }
    var isObject: Bool { value is [String: Any] }

    /// A text, or a number as text.
    var string: String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    var double: Double? { (value as? NSNumber)?.doubleValue }
    var bool: Bool { (value as? NSNumber)?.boolValue ?? false }

    func text(_ key: String) -> String { self[key]?.string ?? "" }

    /// `value` as JSON, for a script or a file.
    static func write(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }
}
