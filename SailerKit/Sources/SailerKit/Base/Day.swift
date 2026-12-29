import Foundation

/// A date in a calendar on the wall, without an hour or a time zone.
public struct Day: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    /// Days since 1 January 1970.
    public let number: Int

    public init(number: Int) { self.number = number }

    public init(_ year: Int, _ month: Int, _ day: Int) {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        number = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    /// "2026-12-24".
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard text.count == 10, parts.count == 3 else { return nil }
        self.init(checked: parts[0], parts[1], parts[2])
    }

    init?(checked year: Int, _ month: Int, _ day: Int) {
        self.init(year, month, day)
        guard (1...12).contains(month), day >= 1, self.year == year, self.month == month, self.day == day else { return nil }
    }

    private var civil: (year: Int, month: Int, day: Int) {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    public var year: Int { civil.year }
    public var month: Int { civil.month }
    public var day: Int { civil.day }

    /// 1 is Monday, 7 is Sunday.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 + 1 }
    public var isWeekend: Bool { weekday >= 6 }
    public var monday: Day { self + (1 - weekday) }
    public var firstOfMonth: Day { Day(year, month, 1) }

    /// The week of the year, as ISO 8601 counts them.
    public var week: Int {
        let thursday = monday + 3
        return (thursday.number - Day(thursday.year, 1, 1).number) / 7 + 1
    }

    /// The same day `count` months later, or that month's last one.
    public func adding(months count: Int) -> Day {
        let index = year * 12 + month - 1 + count
        let first = Day(index / 12, index % 12 + 1, 1)
        let next = Day((index + 1) / 12, (index + 1) % 12 + 1, 1)
        return first + min(day - 1, next.number - first.number - 1)
    }

    public var description: String { let c = civil; return String(format: "%04d-%02d-%02d", c.year, c.month, c.day) }

    public static func + (day: Day, days: Int) -> Day { Day(number: day.number + days) }
    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }

    // --- As an instant ---

    public init(_ date: Date, in zone: TimeZone) {
        let c = Self.calendar(zone).dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    /// The start of the day in `zone`.
    public func start(in zone: TimeZone) -> Date {
        let c = civil
        return Self.calendar(zone).date(from: DateComponents(year: c.year, month: c.month, day: c.day))!
    }

    public static func today(in zone: TimeZone = .current) -> Day { Day(Date(), in: zone) }

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The site's days are Chile's, wherever the phone is.
    public static let chile = TimeZone(identifier: "America/Santiago")!
}

/// A date and a time of day, without a time zone.
public struct Moment: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let day: Day
    /// Minutes since midnight.
    public let minute: Int

    public init(_ day: Day, minute: Int = 0) {
        self.day = day
        self.minute = minute
    }

    public init(_ date: Date, in zone: TimeZone) {
        let c = Day.calendar(zone).dateComponents([.hour, .minute], from: date)
        self.init(Day(date, in: zone), minute: c.hour! * 60 + c.minute!)
    }

    private var total: Int { day.number * 1440 + minute }

    public func adding(minutes: Int) -> Moment {
        let sum = total + minutes
        let days = sum >= 0 ? sum / 1440 : (sum - 1439) / 1440
        return Moment(Day(number: days), minute: sum - days * 1440)
    }

    public func minutes(since other: Moment) -> Int { total - other.total }
    public func adding(days: Int) -> Moment { Moment(day + days, minute: minute) }

    /// "08:30".
    public var time: String { Self.time(minute) }
    public static func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    /// The minutes since midnight in "8:30".
    public static func minute(_ time: String) -> Int? {
        let parts = time.trimmed.split(separator: ":").map { Int($0) }
        guard parts.count >= 2, let hour = parts[0], let minute = parts[1], (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    public var description: String { "\(day)T\(time)" }
    public static func < (a: Moment, b: Moment) -> Bool { a.total < b.total }
}
