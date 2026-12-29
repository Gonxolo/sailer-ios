import Foundation

/// Taking attendance by scanning the students' codes. The site's own page does all
/// the talking to the server (see `SiteScripts.check`): it queues each code and
/// sends the queue in batches, so what's scanned offline is kept and retried.
public enum Attendance {
    public struct Student: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let photo: String?
        /// Whether the server already has it.
        public let isSent: Bool
    }

    /// What `SiteScripts.scannedStudents` answers; nil while the page isn't usable yet.
    public static func students(_ json: String) -> [Student]? {
        JSON(json)?["students"]?.array?.map {
            let photo = $0.text("photo")
            return Student(id: $0.text("id"), name: $0.text("name"), photo: photo.hasPrefix("https://") ? photo : nil, isSent: $0["sent"]?.bool ?? false)
        }
    }

    public enum Result: Hashable, Sendable {
        case new(String), again(String), unknown

        /// What `SiteScripts.check` answers.
        public init?(_ json: String) {
            guard let answer = JSON(json) else { return nil }
            switch answer.text("status") {
            case "new": self = .new(answer.text("name").trimmed)
            case "again": self = .again(answer.text("name").trimmed)
            case "unknown": self = .unknown
            default: return nil
            }
        }
    }

    /// A code in front of the camera is read many times a second: it's handled once,
    /// then ignored until it has been out of sight for a while.
    public struct Reader: Sendable {
        private var last: String?
        private var seen = 0.0

        public init() {}

        public enum Reading: Hashable, Sendable { case code(String), wrong }

        /// Nil if there's nothing to do about it. `now` is in seconds.
        public mutating func read(_ raw: String, now: Double, isBusy: Bool) -> Reading? {
            // Sometimes prefixed, which the site's own scanner strips too.
            let code = raw.trimmed.without(prefix: "ucampus")
            let isRecent = code == last && now - seen < 3
            if code == last { seen = now }
            if isRecent || isBusy { return nil }
            (last, seen) = (code, now)
            // The page builds a CSS selector out of it.
            return Self.valid.matches(code) ? .code(code) : .wrong
        }

        private static let valid = Pattern("^[A-Za-z0-9]{1,64}$")
    }
}
