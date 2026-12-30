import Foundation

/// What goes along with a bug report: the page on screen, a picture of it and, if the
/// app closed on its own, why. Nothing leaves the phone by itself: it's left written
/// in a mail for the user to send.
public struct BugReport: Identifiable, Sendable {
    public struct Attachment: Sendable {
        public let name: String
        public let type: String
        public let data: Data
    }

    public static let address = "dev.sailer@erz.cl"
    /// The start of a crash that goes in the text; the whole of it goes attached.
    private static let crashLines = 12

    public let id = UUID()
    public let url: String?
    /// As the site sent it.
    public let html: String?
    /// A PNG.
    public let screen: Data?
    public let crash: String?

    public init(url: String? = nil, html: String? = nil, screen: Data? = nil, crash: String? = nil) {
        self.url = url
        self.html = html.flatMap { $0.isEmpty ? nil : $0 }
        self.screen = screen
        self.crash = crash
    }

    public func subject(_ version: String) -> String {
        guard let crash else { return "Sailer iOS \(version): bug" }
        return "Sailer iOS \(version): crash, " + (crash.components(separatedBy: "\n").first ?? "")
    }

    /// `device` says which app, system and phone it was.
    public func body(_ comment: String, device: String) -> String {
        let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            comment.isEmpty ? nil : comment,
            (["---", device] + [url].compactMap { $0 }).joined(separator: "\n"),
            crash?.components(separatedBy: "\n").prefix(Self.crashLines).joined(separator: "\n"),
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    public func attachments(page: Bool, screen withScreen: Bool) -> [Attachment] {
        var all: [Attachment] = []
        if let crash { all.append(Attachment(name: "crash.txt", type: "text/plain", data: Data(crash.utf8))) }
        // The mark says it's UTF-8, whatever the page says of itself.
        if page, let html { all.append(Attachment(name: "page.html", type: "text/html", data: Data([0xEF, 0xBB, 0xBF]) + Data(html.utf8))) }
        if withScreen, let screen { all.append(Attachment(name: "screen.png", type: "image/png", data: screen)) }
        return all
    }
}

/// The last page that was loaded, kept in a file: what a crash is most likely about.
/// iOS only tells of a crash the next time the app is opened.
public struct LastPage: Codable, Sendable {
    public let url: String
    public let html: String

    public init(url: String, html: String) {
        self.url = url
        self.html = html
    }

    public init?(from file: URL) {
        guard let data = try? Data(contentsOf: file), let page = try? JSONDecoder().decode(LastPage.self, from: data) else { return nil }
        self = page
    }

    public func write(to file: URL) {
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtection]
        #else
        let options: Data.WritingOptions = .atomic
        #endif
        try? JSONEncoder().encode(self).write(to: file, options: options)
    }
}
