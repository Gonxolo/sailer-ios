import Foundation

/// Reads the iCal export of a u-cursos.cl calendar (`<calendar>/ical`), just
/// enough for its own output:
///
/// - Schedule blocks have a role icon (`IMAGE` under `/cargos/`) and a `SUMMARY`
///   of `<type> - <course>\n<rooms>`.
/// - Events added to a calendar have `SUMMARY` `<title> - <course/community>`.
/// - Times are UTC (`...Z`), shown in the calendar's `X-WR-TIMEZONE`; all-day
///   events are `VALUE=DATE` (with a stray `Z`) and include their `DTEND` day.
/// - A few use a weekly/daily `RRULE`.
/// - Commas come out as `$1` instead of `\,` (a bug in the site's escaping).
public struct ICalendar: Sendable {
    public let name: String?
    public let events: [CalendarEvent]

    private static let mostOccurrences = 500
    private static let folded = Pattern("\n[ \t]")
    private typealias Fields = [String: (head: String, value: String)]

    public init(_ text: String) {
        // Unfold continuation lines (RFC 5545 3.1).
        let lines = Self.folded.replace(text.replacingOccurrences(of: "\r\n", with: "\n"), "").components(separatedBy: "\n")
        var zone = Day.chile
        var name: String?
        var raw: [Fields] = []
        var current: Fields?
        for line in lines {
            if line == "BEGIN:VEVENT" { current = [:]; continue }
            if line == "END:VEVENT" {
                if let current { raw.append(current) }
                current = nil
                continue
            }
            guard let colon = line.firstIndex(of: ":"), colon > line.startIndex else { continue }
            let head = String(line[..<colon])
            let value = String(line[line.index(after: colon)...])
            let key = head.before(";")
            if current != nil { current?[key] = (head, value) } else if key == "X-WR-TIMEZONE" { zone = TimeZone(identifier: value.trimmed) ?? zone } else if key == "X-WR-CALNAME" { name = Self.unescape(value).without(suffix: " - U-Cursos") }
        }
        self.name = name
        events = raw.flatMap { Self.events($0, zone) }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    private static func events(_ fields: Fields, _ zone: TimeZone) -> [CalendarEvent] {
        guard let from = fields["DTSTART"] else { return [] }
        let isAllDay = from.head.contains("VALUE=DATE") && !from.head.contains("DATE-TIME")
        guard let start = time(from.value, isAllDay, zone) else { return [] }
        let end = fields["DTEND"].flatMap { time($0.value, isAllDay, zone) }.map { max($0, start) } ?? start
        let summary = unescape(fields["SUMMARY"]?.value ?? "")
        let url = fields["URL"]?.value.trimmed
        var event = CalendarEvent(
            id: fields["UID"]?.value ?? from.value + "|" + summary, start: start, end: end, isAllDay: isAllDay, kind: CalendarEvent.other, title: summary.trimmed,
            url: url?.hasPrefix("https://") == true ? url : nil
        )
        if fields["IMAGE"]?.value.contains("/cargos/") == true {
            let line = summary.before("\n")
            event.kind = line.before(" - ").trimmed
            event.title = line.after(" - ").trimmed
            event.rooms = summary.after("\n", missing: "").trimmed.orNil
        } else if summary.contains(" - ") {
            event.title = summary.beforeLast(" - ").trimmed
            event.source = summary.afterLast(" - ").trimmed
        }
        guard let rule = fields["RRULE"]?.value else { return [event] }
        return expand(event, rule, zone)
    }

    // FREQ=DAILY|WEEKLY with INTERVAL, COUNT or UNTIL, and BYDAY for weekly.
    private static func expand(_ first: CalendarEvent, _ rule: String, _ zone: TimeZone) -> [CalendarEvent] {
        let parts = Dictionary(rule.components(separatedBy: ";").map { ($0.before("="), $0.after("=", missing: "")) }) { $1 }
        let isWeekly = parts["FREQ"] == "WEEKLY"
        guard isWeekly || parts["FREQ"] == "DAILY" else { return [first] }
        let step = max(parts["INTERVAL"].flatMap { Int($0) } ?? 1, 1) * (isWeekly ? 7 : 1)
        let count = min(parts["COUNT"].flatMap { Int($0) } ?? mostOccurrences, mostOccurrences)
        let until = parts["UNTIL"].flatMap { time($0, $0.count <= 9, zone) }
        let weekdays = (parts["BYDAY"] ?? "").components(separatedBy: ",").compactMap { weekdayNames.firstIndex(of: String($0.suffix(2))) }.sorted()
        let length = first.end.minutes(since: first.start)

        var result: [CalendarEvent] = []
        var period = first.start
        while result.count < count {
            let starts = isWeekly && !weekdays.isEmpty
                ? weekdays.map { Moment(period.day.monday + $0, minute: period.minute) }.filter { $0 >= first.start } : [period]
            for start in starts {
                if until.map({ start > $0 }) == true || result.count >= count { return result }
                var event = first
                event.id = "\(first.id)@\(start)"
                event.start = start
                event.end = start.adding(minutes: length)
                result.append(event)
            }
            period = period.adding(days: step)
        }
        return result
    }

    private static let weekdayNames = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    private static let utc = TimeZone(identifier: "UTC")!

    private static func time(_ text: String, _ isAllDay: Bool, _ zone: TimeZone) -> Moment? {
        let v = Array(text.trimmed)
        func number(_ from: Int, _ length: Int) -> Int? { v.count >= from + length ? Int(String(v[from..<(from + length)])) : nil }
        guard let year = number(0, 4), let month = number(4, 2), let date = number(6, 2), let day = Day(checked: year, month, date) else { return nil }
        if isAllDay || v.count <= 9 { return Moment(day) }
        guard v[8] == "T", let hour = number(9, 2), let minute = number(11, 2), hour < 24, minute < 60 else { return nil }
        let moment = Moment(day, minute: hour * 60 + minute)
        guard v.last == "Z" else { return moment }
        return Moment(day.start(in: utc).addingTimeInterval(Double(moment.minute) * 60), in: zone)
    }

    private static func unescape(_ value: String) -> String {
        var result = ""
        var isEscaped = false
        for c in value {
            if isEscaped {
                result.append(c == "n" || c == "N" ? "\n" : c)
                isEscaped = false
            } else if c == "\\" { isEscaped = true } else { result.append(c) }
        }
        return (isEscaped ? result + "\\" : result).replacingOccurrences(of: "$1", with: ",")
    }
}
