import Foundation

/// The site's forms are ISO-8859-1.
public enum SiteEncoding {

    public enum Charset { case utf8, windows1252 }

    private static let name = Pattern("charset=\"?([\\w-]+)", .caseInsensitive)

    /// How to read an answer of `contentType`. Pages say they're ISO-8859-1 but,
    /// as browsers take for granted, are Windows-1252: the same with dashes,
    /// curly quotes and "€" added. Some of the answers to scripts are UTF-8.
    public static func charset(of contentType: String?) -> Charset {
        guard let found = name.find(contentType ?? "")?[1].lowercased() else { return .utf8 }
        return ["iso-8859-1", "windows-1252", "latin1", "us-ascii"].contains(found) ? .windows1252 : .utf8
    }

    public static func decode(_ data: Data, _ charset: Charset) -> String {
        switch charset {
        case .utf8:
            return String(decoding: data, as: UTF8.self)
        case .windows1252:
            var scalars = String.UnicodeScalarView()
            for byte in data {
                let code = (0x80...0x9F).contains(byte) ? extra[Int(byte) - 0x80] : UInt32(byte)
                scalars.append(UnicodeScalar(code) ?? "\u{FFFD}")
            }
            return String(scalars)
        }
    }

    // What Windows-1252 has where ISO-8859-1 has control characters.
    private static let extra: [UInt32] = [
        0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
        0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
    ]

    /// `text` in the site's encoding; what it can't hold (emoji, "€") as HTML
    /// entities, which is what browsers send.
    public static func bytes(_ text: String) -> Data {
        var data = Data()
        // Accents typed as a letter and a mark become the one letter the site knows.
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.value < 256 { data.append(UInt8(scalar.value)) } else { data.append(contentsOf: "&#\(scalar.value);".utf8) }
        }
        return data
    }

    /// For an address or a form, as `application/x-www-form-urlencoded`.
    public static func encode(_ text: String) -> String {
        var out = ""
        for byte in bytes(text) {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x2E, 0x5F, 0x2A: out.append(Character(UnicodeScalar(byte)))
            case 0x20: out += "+"
            default: out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    public static func encode(_ fields: [FormValue]) -> String {
        fields.map { encode($0.name) + "=" + encode($0.value) }.joined(separator: "&")
    }
}

/// One of the values a form sends.
public struct FormValue: Hashable, Sendable, Codable {
    public var name: String
    public var value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}
