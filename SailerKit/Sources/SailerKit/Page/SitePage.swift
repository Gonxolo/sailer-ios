import Foundation

/// A u-cursos.cl page as data, read from its HTML by `PageParser` and drawn by
/// the app's PageView. All addresses are absolute.
public struct SitePage: Hashable, Sendable {
    public var url: String
    /// The site's name for the section: "foro", "material_docente", "notas"...
    public var module: String
    public var place: SitePlace
    public var tabs: [Tab] = []
    /// The page's buttons: "Agregar Mensaje", "Descargar"...
    public var actions: [Link] = []
    public var blocks: [Block] = []
    /// The next page of a paginated list.
    public var next: String?
    /// The form a forum's "Responder" fills in, with the message's id left empty.
    public var replyForm: SiteForm?
    /// Where the list of what's inside a compressed file is (see `Archive`).
    public var contents: String?
    /// What the page's `Entry`s fill in.
    public var roster: Roster?
}

public struct Tab: Hashable, Sendable {
    public var label: String
    public var url: String
    public var isSelected: Bool
}

/// A link, or with `post` a button that opens a page by posting to it.
public struct Link: Hashable, Sendable, Codable {
    public var label: String
    public var url: String
    public var post: [FormValue]?
    /// Changes or deletes something: ask first.
    public var needsConfirmation = false
    /// Answers with a file, not a page.
    public var isDownload = false

    public init(_ label: String, _ url: String, post: [FormValue]? = nil, needsConfirmation: Bool = false, isDownload: Bool = false) {
        self.label = label
        self.url = url
        self.post = post
        self.needsConfirmation = needsConfirmation
        self.isDownload = isDownload
    }
}

public struct Person: Hashable, Sendable {
    public var name: String
    public var avatar: String?
    public var url: String?
    public var role: Role?

    public init(_ name: String, avatar: String? = nil, url: String? = nil, role: Role? = nil) {
        self.name = name
        self.avatar = avatar
        self.url = url
        self.role = role
    }

    /// `avatar`, unless it's the initials the site draws for whoever has no photo.
    public var photo: String? { avatar.flatMap { $0.contains("/images/siglas/") ? nil : $0 } }

    /// The official photo at 200x300 instead of 80x80; the ones uploaded to U-Cursos have no larger version.
    public var largePhoto: String? { photo.flatMap(Self.official.find).map { $0[1] + "_200" + $0[2] } }

    private static let official = Pattern("^(https://ucampus\\.[^/]+/.+(?<!_200))(\\.[a-z]+)$", .caseInsensitive)
}

/// What someone is in the course ("Estudiante", "Profesor de Cátedra"), with the site's icon for it.
public struct Role: Hashable, Sendable {
    public var name: String
    public var icon: String
}

public enum Brand: String, CaseIterable, Sendable { case link, whatsapp, telegram, instagram, x, facebook, linkedin }

public enum Tone: String, Sendable { case none, ok, warn, wrong, info }

/// With `people`, the address that answers with who it counts (see `PageParser.people`).
public struct Pill: Hashable, Sendable {
    public var text: String
    public var tone = Tone.none
    public var people: String?

    public init(_ text: String, _ tone: Tone = .none, people: String? = nil) {
        self.text = text
        self.tone = tone
        self.people = people
    }
}

/// A table column's value in a row.
public struct Cell: Hashable, Sendable {
    public var label: String
    public var text: String
    public var tone = Tone.none

    public init(_ label: String, _ text: String, _ tone: Tone = .none) {
        self.label = label
        self.text = text
        self.tone = tone
    }
}

/// A part of a `Shares`.
public struct Share: Hashable, Sendable {
    public var label: String
    public var amount: Double
    public var text: String
    public var tone: Tone
}

/// A part of an `Item`'s bar, in the site's `color` (0xRRGGBB) if its `tone` doesn't say which.
public struct Part: Hashable, Sendable {
    public var label: String
    public var amount: Double
    public var tone = Tone.none
    public var color: Int?

    public init(label: String, amount: Double, tone: Tone = .none, color: Int? = nil) {
        self.label = label
        self.amount = amount
        self.tone = tone
        self.color = color
    }
}

public struct Star: Hashable, Sendable {
    public var isOn: Bool
    public var url: String
}

/// A piece of a page.
public enum Block: Hashable, Sendable {
    case heading(String)
    case fold(Fold)
    case text(html: String, tone: Tone = .none)
    case empty(String)
    /// The site's mascot, only there to greet.
    case doodle(String)
    case item(Item)
    case entry(Entry)
    /// How many are in each state of the page's roster, as it changes.
    case tally
    case grade(Grade)
    case post(Post)
    case field(Field)
    case profile(Person, [Field])
    case preview(Preview)
    case bar(Bar)
    case shares(Shares)
    /// The same thing seen in different ways, one at a time: by day, by week.
    case charts([Chart])
    case question(Question)
    case photos([Photo])
    /// Settings the site saves as soon as they're tapped.
    case switches(String, [Switch])
    /// A choice that reloads the page: a period, a category, a grade scale.
    case filter(String, [Tab])
    case search(Search)
    case form(SiteForm)

    public var item: Item? { if case .item(let it) = self { it } else { nil } }
    public var post: Post? { if case .post(let it) = self { it } else { nil } }
    public var fold: Fold? { if case .fold(let it) = self { it } else { nil } }
    public var entry: Entry? { if case .entry(let it) = self { it } else { nil } }
    public var form: SiteForm? { if case .form(let it) = self { it } else { nil } }
    public var field: Field? { if case .field(let it) = self { it } else { nil } }
    public var isHeading: Bool { if case .heading = self { true } else { false } }
}

/// A heading that hides its `rows`, nil until they're asked for at `url`.
public struct Fold: Hashable, Sendable {
    public var text: String
    public var url: String
    public var rows: [Block]?
    public var isOpen: Bool
    public var isLoading = false
}

/// A list row: a material, a grade, a member, a search result...
public struct Item: Hashable, Sendable {
    public var title: String
    public var url: String?
    public var subtitle = ""
    public var person: Person?
    public var date = ""
    public var icon: String?
    /// Where it leads, for links outside the site: they have no picture of their own.
    public var brand: Brand?
    public var pills: [Pill] = []
    /// The row's main figure (a grade's average, a count), shown large at its end.
    public var value: Cell?
    public var cells: [Cell] = []
    /// How a whole splits up, drawn as one bar: a class's attendance, the answers to a question.
    public var parts: [Part] = []
    /// More about it, shown when tapped if it has no page of its own.
    public var detail = ""
    public var download: String?
    /// What tapping it shows, if it can be seen without downloading it.
    public var preview: Preview?
    public var star: Star?
    public var isUnread = false
    public var links: [Link] = []
    public var grade: GradeInfo?
    /// Inside a `Fold`: smaller and indented.
    public var isNested = false
}

/// Someone in a `Roster`: how they did, to be changed here.
public struct Entry: Hashable, Sendable, Identifiable {
    public var id: String
    public var person: Person
    public var detail: String
    public var state: SiteForm.Choice?
    public var comment: SiteForm.Text?
    public var isCommentVisible: SiteForm.Check?
    public var grades: [SiteForm.Text]
    public var total: Cell?
    /// What the student was told about the grade.
    public var note: String
    public var date: String
    /// No longer in the course.
    public var isGone: Bool

    public var fields: [SiteForm.Field] {
        [state.map(SiteForm.Field.choice), comment.map(SiteForm.Field.text), isCommentVisible.map(SiteForm.Field.check)].compactMap { $0 }
            + grades.map(SiteForm.Field.text)
    }
}

/// The top of a grade's page; `cells` are its questions.
public struct Grade: Hashable, Sendable {
    public var title: String
    public var category: String
    public var date: String
    public var value: Cell?
    public var cells: [Cell]
    public var consult: Link?
}

/// A message: a forum's, a mail's, a blog entry or news.
public struct Post: Hashable, Sendable {
    public var id: String
    public var title = ""
    public var url: String?
    public var person: Person?
    public var date = ""
    public var html = ""
    public var depth = 0
    public var pills: [Pill] = []
    public var star: Star?
    public var isUnread = false
    public var links: [Link] = []
    public var canReply = false
    /// In a conversation, the name of who it answers, if it isn't who started it.
    public var answers = ""
    /// A reply by whoever started the conversation.
    public var isByStarter = false
}

/// A row of a details table. If it lists `people`, `html` is whatever else it says and `more` answers with all of them.
public struct Field: Hashable, Sendable {
    public var label: String
    public var html: String
    public var people: [Person] = []
    public var more: Link?
}

/// A PDF or an image that can be seen without leaving for another app.
public struct Preview: Hashable, Sendable {
    public var url: String
    public var name: String

    private var kind: String { name.afterLast(".", missing: "").lowercased() }
    public var isPDF: Bool { kind == "pdf" }
    public var isImage: Bool { ["png", "jpg", "jpeg", "gif", "webp", "bmp", "heic"].contains(kind) }
}

/// A poll option's share of the votes.
public struct Bar: Hashable, Sendable {
    public var label: String
    public var value: String
    public var percent: Double
    public var tone: Tone
}

/// How a whole splits up, with its main figure: the attendance to a course.
public struct Shares: Hashable, Sendable {
    public var label: String
    public var value: String
    public var shares: [Share]
    public var totals: [Cell]
    public var notes: [String]
}

/// Points along `names`, as bars, or as a web with a line per series (`isRadar`).
/// `isHistogram`: how many people got each grade; the last series has the bar the user is in.
public struct Chart: Hashable, Sendable {
    public var label: String
    public var names: [String]
    public var series: [Series]
    public var isRadar = false
    public var max = 0.0
    public var isHistogram = false
}

public struct Series: Hashable, Sendable {
    public var name: String
    public var values: [Double]
    public var tone = Tone.none
}

/// What a grade's page needs besides its row: where the class's `statistics` are, and the form to ask about it.
public struct GradeInfo: Hashable, Sendable {
    public var category: String
    public var statistics: String
    public var consult: Link?
}

/// A question of a finished test, with what was answered.
public struct Question: Hashable, Sendable {
    /// "#3"; empty for the instructions between questions.
    public var number: String
    public var html: String
    public var options: [Answer]
    /// What was written, if there was nothing to choose from; for instructions, the rest of them.
    public var answer: String
    public var points: String
    public var tone: Tone
    public var comments: String
}

/// An option of a `Question`; `points` is what it was worth.
public struct Answer: Hashable, Sendable {
    public var text: String
    public var points: String
    public var isChosen: Bool
}

public struct Photo: Hashable, Sendable {
    public var thumbnail: String
    public var full: String
    public var caption: String
}

public struct Switch: Hashable, Sendable {
    public var label: String
    public var isOn: Bool
    public var url: String
}

/// A search box; `url` takes the text as `parameter`.
public struct Search: Hashable, Sendable {
    public var hint: String
    public var value: String
    public var url: String
    public var parameter: String

    /// The page with what's found for `text`.
    public func address(for text: String) -> String { SiteURL.adding(url, [(parameter, text.trimmed)]) }
}
