/// A form that changes something on the site.
public struct SiteForm: Hashable, Sendable {
    public var action: String
    public var isMultipart: Bool
    public var fields: [Field]
    public var submits: [Submit]
    /// Whether everything it asks for was understood; if not, it's left to the site.
    public var isComplete = true

    /// The value of "Otro...".
    public static let other = "+"

    /// `group` ties it to the fields that only matter for it (see `Field.group`).
    public struct Submit: Hashable, Sendable {
        public var label: String
        public var name: String?
        public var value: String
        public var group: String?
    }

    public enum Field: Hashable, Sendable {
        case hidden(Hidden), text(Text), choice(Choice), check(Check), date(Date), time(Time), recipients(Recipients), file(File)
        /// Something the form only shows.
        case info(Info)
        case section(Section)

        public var name: String {
            switch self {
            case .hidden(let it): it.name
            case .text(let it): it.name
            case .choice(let it): it.name
            case .check(let it): it.name
            case .date(let it): it.name
            case .time(let it): it.name
            case .recipients(let it): it.name
            case .file(let it): it.name
            case .info, .section: ""
            }
        }

        public var label: String {
            switch self {
            case .hidden: ""
            case .text(let it): it.label
            case .choice(let it): it.label
            case .check(let it): it.label
            case .date(let it): it.label
            case .time(let it): it.label
            case .recipients(let it): it.label
            case .file(let it): it.label
            case .info(let it): it.label
            case .section(let it): it.label
            }
        }

        public var isRequired: Bool {
            switch self {
            case .text(let it): it.isRequired
            case .choice(let it): it.isRequired
            case .check(let it): it.isRequired
            case .date(let it): it.isRequired
            case .time(let it): it.isRequired
            case .recipients(let it): it.isRequired
            case .file(let it): it.isRequired
            case .hidden, .info, .section: false
            }
        }

        /// Fields hidden until asked for, like a mail's scheduled date.
        public var group: String? {
            switch self {
            case .hidden: nil
            case .text(let it): it.group
            case .choice(let it): it.group
            case .check(let it): it.group
            case .date(let it): it.group
            case .time(let it): it.group
            case .recipients(let it): it.group
            case .file(let it): it.group
            case .info(let it): it.group
            case .section(let it): it.group
            }
        }

        public var isHidden: Bool { if case .hidden = self { true } else { false } }
    }

    public struct Hidden: Hashable, Sendable {
        public var name: String
        public var value: String
    }

    public enum TextKind: Sendable { case line, email, number, plain, rich }

    public struct Text: Hashable, Sendable {
        public var name: String
        public var label: String
        public var value = ""
        public var kind = TextKind.line
        public var hint = ""
        public var maxLength = 0
        public var isRequired = false
        public var group: String?
        /// The site's explanation of it.
        public var note = ""
    }

    /// `detail` is its second line; `image`, what picking it looks like.
    public struct Option: Hashable, Sendable {
        public var value: String
        public var label: String
        public var detail = ""
        public var image: String?
    }

    public struct Choice: Hashable, Sendable {
        public var name: String
        public var label: String
        public var options: [Option]
        public var selected: String?
        /// Where the text goes when "Otro..." is picked.
        public var otherName: String?
        public var isRequired = false
        public var group: String?
        public var note = ""
        /// The site shows all of them at once, instead of in a menu.
        public var isOpen = false
    }

    public struct Check: Hashable, Sendable {
        public var name: String
        public var label: String
        public var value: String
        public var isChecked: Bool
        /// "Todo el día": the form's times don't apply while it's checked.
        public var hidesTimes = false
        public var isRequired = false
        public var group: String?
    }

    /// A date; the site takes it as the epoch seconds of its midnight.
    public struct Date: Hashable, Sendable {
        public var name: String
        public var label: String
        public var epochSeconds: Int?
        public var isRequired = false
        public var group: String?
    }

    /// A time of day, as "HH:mm".
    public struct Time: Hashable, Sendable {
        public var name: String
        public var label: String
        public var value: String
        public var isRequired = false
        public var group: String?
    }

    public struct Recipient: Hashable, Sendable {
        public var name: String
        public var value: String
        public var label: String
        public var role: String
        public var isChecked: Bool
    }

    /// Many checkboxes under one label: who a mail is for.
    public struct Recipients: Hashable, Sendable, Identifiable {
        public var id: String { name + label }
        public var name: String
        public var label: String
        public var options: [Recipient]
        public var isRequired = false
        public var group: String?
    }

    /// Files are uploaded first; `name` ("archivo[]") then takes what the site answers.
    public struct File: Hashable, Sendable {
        public var name: String
        public var label: String
        public var isRequired = false
        public var group: String?
        /// The choice it belongs to, by name and value: "Personalizado..."
        public var onlyWith: FormValue?
    }

    public struct Info: Hashable, Sendable {
        public var label: String
        public var html: String
        public var group: String?
        public var image: String?
        public var links: [Link] = []
    }

    public struct Section: Hashable, Sendable {
        public var label: String
        public var group: String?
        public var note = ""
    }
}
