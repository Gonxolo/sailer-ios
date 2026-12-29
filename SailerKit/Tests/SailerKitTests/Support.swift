import XCTest
@testable import SailerKit

// Shorter ways to write down what a test expects.

extension Collection {
    /// The only element.
    var single: Element {
        precondition(count == 1, "\(count) elements instead of one")
        return first!
    }
}

func pair<T>(_ list: [T]) -> (T, T) {
    precondition(list.count == 2, "\(list.count) elements instead of two")
    return (list[0], list[1])
}

extension Block {
    var question: Question? { if case .question(let it) = self { it } else { nil } }
    var grade: Grade? { if case .grade(let it) = self { it } else { nil } }
    var shares: Shares? { if case .shares(let it) = self { it } else { nil } }
    var charts: [Chart]? { if case .charts(let it) = self { it } else { nil } }
    var filter: [Tab]? { if case .filter(_, let it) = self { it } else { nil } }
    var profile: (person: Person, fields: [Field])? { if case .profile(let person, let fields) = self { (person, fields) } else { nil } }
    var text: String? { if case .text(let html, _) = self { html } else { nil } }
    var heading: String? { if case .heading(let it) = self { it } else { nil } }
    var isSwitches: Bool { if case .switches = self { true } else { false } }
}

extension SiteForm.Field {
    var asText: SiteForm.Text? { if case .text(let it) = self { it } else { nil } }
    var asChoice: SiteForm.Choice? { if case .choice(let it) = self { it } else { nil } }
    var asCheck: SiteForm.Check? { if case .check(let it) = self { it } else { nil } }
    var asDate: SiteForm.Date? { if case .date(let it) = self { it } else { nil } }
    var asFile: SiteForm.File? { if case .file(let it) = self { it } else { nil } }
    var asInfo: SiteForm.Info? { if case .info(let it) = self { it } else { nil } }
}

/// What a field holds, as the field it is.
protocol FieldPart { var field: SiteForm.Field { get } }
extension SiteForm.Text: FieldPart { var field: SiteForm.Field { .text(self) } }
extension SiteForm.Choice: FieldPart { var field: SiteForm.Field { .choice(self) } }
extension SiteForm.Check: FieldPart { var field: SiteForm.Field { .check(self) } }
extension SiteForm.Date: FieldPart { var field: SiteForm.Field { .date(self) } }
extension SiteForm.Time: FieldPart { var field: SiteForm.Field { .time(self) } }
extension SiteForm.File: FieldPart { var field: SiteForm.Field { .file(self) } }
extension SiteForm.Recipients: FieldPart { var field: SiteForm.Field { .recipients(self) } }

extension FormState {
    subscript(_ part: FieldPart) -> String {
        get { self[part.field] }
        set { self[part.field] = newValue }
    }
    func isShown(_ part: FieldPart) -> Bool { isShown(part.field) }
}

extension RosterState {
    subscript(_ part: FieldPart) -> String {
        get { self[part.field] }
        set { self[part.field] = newValue }
    }
}

extension [FormValue] {
    /// "name=value".
    var plain: [String] { map { "\($0.name)=\($0.value)" } }
}
