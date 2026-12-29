import Foundation
import SwiftSoup

/// A form with a row per person of the course: the attendance to a class, the
/// grades of an evaluation. Its rows are `Entry`s.
public struct Roster: Hashable, Sendable {
    public var form: SiteForm
    /// How grades are written; nil if there are none.
    public var scale: GradeScale?
    /// What an attendance can be; the first is not knowing.
    public var states: [State]

    public struct State: Hashable, Sendable {
        public var value: String
        public var label: String
        public var tone: Tone
    }
}

/// The site's rule for what's typed as a grade: only its digits count.
public struct GradeScale: Hashable, Sendable {
    public var min: Double
    public var max: Double
    public var decimals: Int

    /// "55" and "5,5" are "5.5"; nil if it's off the scale. Empty means no grade.
    public func normalize(_ text: String) -> String? {
        let digits = text.filter { "0"..."9" ~= $0 }
        if digits.isEmpty { return text.trimmed.isEmpty ? "" : nil }
        let padded = digits.padding(toLength: Swift.max(digits.count, decimals + 1), withPad: "0", startingAt: 0)
        let grade = padded.prefix(1) + "." + padded.dropFirst().prefix(decimals)
        guard let number = Double(grade), (min...max).contains(number) else { return nil }
        return String(grade)
    }

    private static let decimalsRule = Pattern("var decimales = (\\d+);")
    private static let range = Pattern("(\\d+(?:\\.\\d+)?) <= valor && valor <= (\\d+(?:\\.\\d+)?)")

    /// Nil if the page's `script` has another rule than the one in `normalize`.
    static func of(_ script: String) -> GradeScale? {
        guard script.contains("nota.substring( 0, 1 ) + '.' + nota.substring( 1,"), let found = range.find(script), let min = Double(found[1]), let max = Double(found[2]), min <= max else { return nil }
        let decimals = decimalsRule.find(script).flatMap { Int($0[1]) } ?? 1
        return (1...3).contains(decimals) ? GradeScale(min: min, max: max, decimals: decimals) : nil
    }
}

/// Reads the forms of `Roster`s.
final class RosterReader {
    /// Without a `roster` there's nothing to fill in: grades worked out from others.
    struct Result { let roster: Roster?, entries: [Entry], isComplete: Bool }

    private let form: Element
    private let url: String
    private let scale: GradeScale?
    private var fields: [SiteForm.Field] = []

    init(_ form: Element, _ url: String, _ scale: GradeScale?) {
        self.form = form
        self.url = url
        self.scale = scale
    }

    private func text(_ e: Element?) -> String { PageParser.text(e) }

    func read(_ table: Element) -> Result {
        let heads = table.all("> thead > tr").last?.all("> th") ?? []
        fields = form.all("input[type=hidden][name]").map { .hidden(SiteForm.Hidden(name: $0["name"], value: $0["value"])) }
        var states: [Roster.State] = []
        var entries: [Entry] = []
        for row in table.all("> tbody > tr") where row.first("h1") != nil {
            if states.isEmpty {
                states = row.all("input[type=radio]").map {
                    let cell = $0.nearest("td")
                    return Roster.State(value: $0["value"], label: text(cell), tone: PageParser.tone(cell))
                }
            }
            entries.append(entry(row, heads))
        }
        // Whatever else the form has would be lost when sending.
        let known = Set(fields.map(\.name))
        let isComplete = !form.all("input[name], select[name], textarea[name]").contains { e in
            !known.contains(e["name"]) && e.nearest(".filtros") == nil && !e.has("copiar") && e["type"] != "submit"
        }
        let hasGrades = entries.contains { !$0.grades.isEmpty }
        let siteForm = SiteForm(
            action: form.address("action").orNil ?? url, isMultipart: form["enctype"].contains("multipart"), fields: fields,
            submits: [SiteForm.Submit(label: "", value: "")]
        )
        return Result(
            roster: fields.contains { !$0.isHidden } ? Roster(form: siteForm, scale: hasGrades ? scale : nil, states: states) : nil,
            entries: entries, isComplete: isComplete && !(hasGrades && scale == nil)
        )
    }

    private func entry(_ row: Element, _ heads: [Element]) -> Entry {
        let cells = row.all("> td")
        let who = cells.first { $0.first("h1") != nil } ?? row
        let name = text(who.first("h1"))
        let link = who.first("h1 a[href]:not(.badge)").flatMap { PageParser.isScript($0) ? nil : $0.address("href") }

        let radios = row.all("input[type=radio][name]")
        let state = radios.first.map { first in
            SiteForm.Choice(name: first["name"], label: name, options: radios.map { SiteForm.Option(value: $0["value"], label: text($0.nearest("td"))) },
                            selected: radios.first { $0.hasAttr("checked") }?["value"])
        }
        let comment = row.first("textarea[name]").map { SiteForm.Text(name: $0["name"], label: name, value: $0.written, kind: .plain, hint: $0["placeholder"]) }
        let isVisible = row.first("input[type=checkbox][name]").map {
            SiteForm.Check(name: $0["name"], label: text($0.nearest("label")), value: $0["value"].orNil ?? "on", isChecked: $0.hasAttr("checked"))
        }
        var grades: [SiteForm.Text] = []
        var total: Cell?
        for (i, cell) in cells.enumerated() {
            let label = text(heads[safe: i])
            if let input = cell.first("input[type=text][name]") {
                grades.append(SiteForm.Text(name: input["name"], label: label, value: input["value"], kind: .number))
            } else if heads[safe: i]?.has("strong") == true, !text(cell).isEmpty {
                total = Cell(label, text(cell), PageParser.tone(cell.first("span")))
            }
        }
        let entry = Entry(
            id: row.id().orNil ?? grades.first?.name ?? name,
            person: Person(name, avatar: who.first("img.foto, img.avatar")?.address("src").orNil, url: link),
            detail: text(who.first("h2")), state: state, comment: comment, isCommentVisible: isVisible, grades: grades, total: total,
            note: who.first(".obs").map { PageParser.richHTML($0).trimmed } ?? "", date: text(row.first(".tiempo_rel")), isGone: row.has("eliminado")
        )
        fields += entry.fields
        return entry
    }
}

/// What has been changed in a `Roster`.
public struct RosterState: Sendable {
    public let roster: Roster
    private var state: FormState
    private let fields: [SiteForm.Field]

    public init(_ roster: Roster) {
        self.roster = roster
        state = FormState(roster.form)
        fields = roster.form.fields.filter { !$0.isHidden }
    }

    public var changed: [SiteForm.Field] { fields.filter { state.isChanged($0) } }
    public var isChanged: Bool { fields.contains { state.isChanged($0) } }
    public func isChanged(_ field: SiteForm.Field) -> Bool { state.isChanged(field) }

    public subscript(_ field: SiteForm.Field) -> String {
        get { state[field] }
        set { state[field] = newValue }
    }

    /// How many people something changed for.
    public func count(_ entries: [Entry]) -> Int { entries.filter { $0.fields.contains { state.isChanged($0) } }.count }

    /// A changed `field` as someone reads it, before and now; nil for a comment, which has no short form.
    public func change(_ field: SiteForm.Field) -> (before: String, now: String)? {
        switch field {
        case .choice(let it):
            func label(_ value: String) -> String { it.options.first { $0.value == value }?.label ?? "–" }
            return (label(state.before(field)), label(state[field]))
        case .text(let it) where it.kind == .number:
            return (state.before(field).orNil ?? "–", (roster.scale?.normalize(state[field]) ?? state[field]).orNil ?? "–")
        default: return nil
        }
    }

    /// How many are in each of the roster's states.
    public func tally(_ entries: [Entry]) -> [(state: Roster.State, count: Int)] {
        let values = entries.compactMap { $0.state.map { state[.choice($0)] } }
        return roster.states.map { state in (state, values.filter { $0 == state.value }.count) }
    }

    /// The changed grades that aren't one in this scale.
    public func invalid() -> [SiteForm.Field] {
        guard let scale = roster.scale else { return [] }
        return changed.filter { if case .text(let it) = $0, it.kind == .number { scale.normalize(state[$0]) == nil } else { false } }
    }

    /// Writes the typed grades as the site does: "55" is 5.5.
    public mutating func normalize() {
        guard let scale = roster.scale else { return }
        for field in changed {
            if case .text(let it) = field, it.kind == .number, let grade = scale.normalize(state[field]) { state[field] = grade }
        }
    }

    /// These changes over the roster as it is on the site now: what others saved
    /// meanwhile stays. Nil if something changed here is no longer in it.
    public func onto(_ now: Roster) -> RosterState? {
        var result = RosterState(now)
        for field in changed {
            guard let there = result.field(field.name) else { return nil }
            result[there] = state[field]
        }
        return result
    }

    private func field(_ name: String) -> SiteForm.Field? { fields.first { $0.name == name } }

    /// What the site's own page sends: all of an attendance, only the grades that changed.
    public func encode() -> [FormValue] {
        let all = state.encode(roster.form.submits[0])
        if roster.scale == nil { return all }
        let sent = Set((roster.form.fields.filter(\.isHidden) + changed).map(\.name))
        return all.filter { sent.contains($0.name) }
    }

    /// Which of these changes `now`, the site's answer to them, doesn't have.
    public func missing(in now: Roster) -> [SiteForm.Field] {
        let saved = RosterState(now)
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n").trimmed }
        return changed.filter { field in saved.field(field.name).map { plain(saved[$0]) } != plain(state[field]) }
    }
}
