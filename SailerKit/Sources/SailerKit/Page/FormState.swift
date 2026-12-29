import Foundation

/// What has been filled in of a `SiteForm`, and what that sends to the site.
public struct FormState: Sendable {
    public let form: SiteForm

    private let initial: [SiteForm.Field: String]
    private var values: [SiteForm.Field: String]
    /// The text of a choice's "Otro...".
    private var others: [SiteForm.Choice: String] = [:]
    private var recipients: Set<SiteForm.Recipient> = []
    private let initialRecipients: Set<SiteForm.Recipient>
    // An event's first and last day.
    private let interval: (start: SiteForm.Date, end: SiteForm.Date)?
    /// Blocks opened by hand: "Programar Envío".
    public var openGroups: Set<String> = []

    public init(_ form: SiteForm) {
        self.form = form
        var values: [SiteForm.Field: String] = [:]
        for field in form.fields {
            switch field {
            case .hidden(let it): values[field] = it.value
            case .text(let it): values[field] = it.value
            case .choice(let it): values[field] = it.selected ?? ""
            case .check(let it): values[field] = it.isChecked ? it.value : ""
            case .date(let it): values[field] = it.epochSeconds.map(String.init) ?? ""
            case .time(let it): values[field] = it.value
            case .recipients(let it): recipients.formUnion(it.options.filter(\.isChecked))
            case .file, .info, .section: break
            }
        }
        self.values = values
        initial = values
        initialRecipients = recipients
        let dates = form.fields.compactMap { if case .date(let it) = $0, it.group == nil, !it.name.hasSuffix("[repetir_hasta]") { it } else { nil } }
        interval = dates.count == 2 ? (dates[0], dates[1]) : nil
    }

    public var isChanged: Bool { values != initial || others.values.contains { !$0.isEmpty } || recipients != initialRecipients }
    public func isChanged(_ field: SiteForm.Field) -> Bool { values[field] != initial[field] }

    /// What `field` had when the page was read.
    public func before(_ field: SiteForm.Field) -> String { initial[field] ?? "" }

    public subscript(_ field: SiteForm.Field) -> String {
        get { values[field] ?? "" }
        set { values[field] = newValue }
    }

    public func other(_ field: SiteForm.Choice) -> String { others[field] ?? "" }
    public mutating func setOther(_ field: SiteForm.Choice, _ text: String) { others[field] = text }

    public func isChecked(_ recipient: SiteForm.Recipient) -> Bool { recipients.contains(recipient) }
    public mutating func setChecked(_ recipient: SiteForm.Recipient, _ isChecked: Bool) {
        if isChecked { recipients.insert(recipient) } else { recipients.remove(recipient) }
    }

    public func date(_ field: SiteForm.Date) -> Day? {
        TimeInterval(self[.date(field)]).map { Day(Date(timeIntervalSince1970: $0), in: Day.chile) }
    }

    /// Sets a date. An interval never ends before it starts: its other end follows.
    public mutating func setDate(_ field: SiteForm.Date, _ day: Day?) {
        self[.date(field)] = day.map { String(Int($0.start(in: Day.chile).timeIntervalSince1970)) } ?? ""
        guard let (start, end) = interval else { return }
        let from = date(start)
        let to = date(end)
        if field == start, let from, to.map({ $0 < from }) ?? true { self[.date(end)] = self[.date(start)] }
        if field == end, let to, from.map({ to < $0 }) ?? true { self[.date(start)] = self[.date(end)] }
    }

    /// In minutes since midnight.
    public func time(_ field: SiteForm.Time) -> Int? { Moment.minute(self[.time(field)]) }

    /// Sets a time. An empty or earlier end of the same day moves to a class's length later.
    public mutating func setTime(_ field: SiteForm.Time, _ minute: Int) {
        self[.time(field)] = Moment.time(minute)
        let times = form.fields.compactMap { if case .time(let it) = $0, it.group == nil { it } else { nil } }
        guard times.count == 2, field == times[0] else { return }
        let end = time(times[1])
        let isSameDay = interval.map { date($0.start) == date($0.end) } ?? true
        if end.map({ isSameDay && $0 <= minute }) ?? true { self[.time(times[1])] = Moment.time(min(minute + 90, 23 * 60 + 59)) }
    }

    /// The rules the site's scripts apply to its forms.
    public func isShown(_ field: SiteForm.Field) -> Bool {
        if field.isHidden { return false }
        if let group = field.group, !openGroups.contains(group) { return false }
        if case .file(let file) = field, let only = file.onlyWith {
            return form.fields.first { if case .choice = $0 { $0.name == only.name } else { false } }.map { self[$0] == only.value } ?? true
        }
        if case .time = field {
            return !form.fields.contains { if case .check(let it) = $0 { it.hidesTimes && !self[$0].isEmpty } else { false } }
        }
        // Only what starts and ends on the same day can repeat.
        if field.name.hasSuffix("[repetir]") { return interval.map { date($0.start) != nil && date($0.start) == date($0.end) } ?? true }
        if field.name.hasSuffix("[repetir_hasta]") {
            return form.fields.first { $0.name.hasSuffix("[repetir]") }.map { isShown($0) && !self[$0].isEmpty } ?? true
        }
        return true
    }

    /// The required fields still empty, for `submit`.
    public func missing(_ submit: SiteForm.Submit, hasFiles: (SiteForm.File) -> Bool) -> [SiteForm.Field] {
        form.fields.filter { field in
            guard field.isRequired, isShown(field), field.group == nil || field.group == submit.group else { return false }
            switch field {
            case .recipients(let it): return !it.options.contains(where: isChecked)
            case .file(let it): return !hasFiles(it)
            // 0 is the site's "none" too.
            case .choice(let it): return self[field] == SiteForm.other && it.otherName != nil ? other(it).trimmed.isEmpty : self[field].isEmpty
            case .info, .section, .hidden: return false
            default: return self[field].trimmed.isEmpty
            }
        }
    }

    /// Everything a browser would send; `files` has what the site answered to each upload.
    public func encode(_ submit: SiteForm.Submit, files: [SiteForm.File: [String]] = [:]) -> [FormValue] {
        var result: [FormValue] = []
        for field in form.fields {
            let value = self[field]
            switch field {
            case .info, .section: break
            case .hidden(let it): result.append(FormValue(it.name, it.value))
            case .choice(let it):
                let chosen = it.name.hasSuffix("[repetir]") && !isShown(field) ? "" : value
                if chosen == SiteForm.other, it.otherName != nil { result.append(FormValue(it.name, other(it).trimmed)) } else if it.options.contains(where: { $0.value == chosen }) { result.append(FormValue(it.name, chosen)) }
            case .check(let it): if !value.isEmpty { result.append(FormValue(it.name, it.value)) }
            case .date(let it): result.append(FormValue(it.name, it.group != nil && it.group != submit.group ? "0" : value.orNil ?? "0"))
            case .recipients(let it): result += it.options.filter(isChecked).map { FormValue($0.name, $0.value) }
            case .file(let it):
                result.append(FormValue(it.name, ""))
                guard isShown(field) else { break }
                for (i, answer) in (files[it] ?? []).enumerated() { result.append(FormValue(it.name.replacingOccurrences(of: "[]", with: "[\(i)]"), answer)) }
            case .text(let it):
                let lines = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
                result.append(FormValue(it.name, it.kind == .plain ? lines : value))
            case .time(let it): result.append(FormValue(it.name, value))
            }
        }
        if let name = submit.name { result.append(FormValue(name, submit.value)) }
        return result
    }

    /// What the site's upload widget puts in the form: the answer, as JavaScript would write it.
    public static func uploadAnswer(_ json: String) -> String? {
        guard let answer = JSON(json.trimmed) else { return nil }
        return (answer.array.map { $0.compactMap(\.string).joined(separator: ",") } ?? answer.string)?.trimmed.orNil
    }
}
