import Foundation
import Observation

/// A form being filled in.
@MainActor @Observable
public final class FormModel: Identifiable {
    public var state: FormState
    public var files: [SiteForm.File: [SiteClient.Upload]] = [:]
    public internal(set) var isSending = false
    /// What was left empty the last time it was to be sent.
    public private(set) var missing: Set<SiteForm.Field> = []
    /// Who it answers, if it's a reply.
    public let title: String

    public init(_ form: SiteForm, title: String = "") {
        state = FormState(form)
        self.title = title
    }

    public var isChanged: Bool { state.isChanged || files.values.contains { !$0.isEmpty } }

    /// Whether it can be sent with `submit`; if not, `missing` says why.
    public func check(_ submit: SiteForm.Submit) -> Bool {
        missing = Set(state.missing(submit) { !(files[$0] ?? []).isEmpty })
        return missing.isEmpty
    }

    /// The first field left empty, to be brought into view.
    public var firstMissing: SiteForm.Field? { state.form.fields.first(where: missing.contains) }

    public func changed(_ field: SiteForm.Field) { missing.remove(field) }

    /// Its groups of fields that are opened by hand, with their titles.
    public var groups: [(id: String, title: String)] {
        var seen: Set<String> = []
        return state.form.fields.compactMap(\.group).filter { seen.insert($0).inserted }.map { group in
            (group, state.form.fields.lazy.compactMap { if case .section(let it) = $0, it.group == group { it.label } else { nil } }.first ?? "")
        }
    }
}
