import Foundation
import Observation

/// One of the site's calendars: every event from its iCal export, in one request
/// for all dates that's kept to open right away and offline, and the holidays
/// from the site's own month pages.
@MainActor @Observable
public final class CalendarModel {
    public let base: String
    /// A person's Horario colours by course; a course's Calendario by type.
    public let isPersonal: Bool

    public private(set) var mode: CalendarAddress.Mode
    public private(set) var day: Day { didSet { needMonths() } }
    /// Each period is a page to swipe through: this is the one with `day`.
    public private(set) var page = CalendarModel.pages.upperBound / 2
    /// This year's past events too, in the summary.
    public var showsPast = false
    public private(set) var hiddenKinds: Set<String>

    public private(set) var events: [CalendarEvent] = []
    public private(set) var semesterWeeks = SemesterWeeks([])
    public private(set) var isLoaded = false
    public private(set) var isLoading = false
    public private(set) var failure: String?
    /// What it's the calendar of, without its code.
    public private(set) var name: String?

    /// The day a page was opened on, which the others are counted from.
    private var anchor: (day: Day, page: Int)
    private var months: [Day: CalendarMonth] = [:]
    @ObservationIgnored private var asked: Set<Day> = []
    @ObservationIgnored private var changesSeen: Int?

    /// The last month page as the site sent it, for a bug report.
    @ObservationIgnored public private(set) var source: SiteClient.Page?

    private let client: SiteRequests
    private let activity: SiteActivity
    private let cache: URL
    private let defaults: UserDefaults
    private weak var host: ScreenHost?

    /// `cache` is a folder for the calendars.
    public init(_ address: CalendarAddress, client: SiteRequests, activity: SiteActivity, host: ScreenHost, cache: URL, defaults: UserDefaults = .standard) {
        base = address.base
        isPersonal = address.isPersonal
        mode = address.mode ?? defaults.string(forKey: Self.modeKey).flatMap(CalendarAddress.Mode.init) ?? .week
        let day = address.day ?? .today()
        self.day = day
        anchor = (day, Self.pages.upperBound / 2)
        hiddenKinds = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
        self.client = client
        self.activity = activity
        self.host = host
        self.cache = cache
        self.defaults = defaults
        if let text = try? String(contentsOf: file("ics"), encoding: .utf8) { set(ICalendar(text)) }
        needMonths()
    }

    // --- Loading ---

    /// Loads it the first time, and again if an event was added or changed.
    public func appear() async { if changesSeen != activity.changes { await refresh() } }

    public func refresh() async {
        if isLoading { return }
        changesSeen = activity.changes
        isLoading = true
        failure = nil
        defer { isLoading = false }
        do {
            let text = try await client.page(base + "ical").html
            guard text.hasPrefix("BEGIN:VCALENDAR") else { throw SiteError.notLoggedIn }
            set(ICalendar(text))
            write(Data(text.utf8), "ics")
            asked = []
            needMonths()
        } catch {
            if Task.isCancelled { changesSeen = nil; return }
            let message = host?.text(error as? SiteError == .notLoggedIn ? "calendar_error_session" : "calendar_error_network", []) ?? ""
            if isLoaded { host?.say(message) } else { failure = message }
        }
    }

    private func set(_ calendar: ICalendar) {
        // Events added to this very calendar name it as their source: nothing to add.
        events = calendar.events.map { event in
            var event = event
            if event.source == calendar.name { event.source = nil }
            return event
        }
        semesterWeeks = SemesterWeeks(events)
        name = isPersonal ? nil : calendar.name.map { Self.code.replace($0, "") }
        isLoaded = true
    }

    /// The site's month pages, for the holidays and links of what's on screen.
    private func needMonths() {
        // Those of the pages next to it too, so their holidays are there when they're seen.
        let around: [Day] = mode == .summary ? [.today()] : (page - 1...page + 1).flatMap { page in
            let day = day(at: page)
            return switch mode {
            case .month, .summary: [day]
            case .agenda: [day, day + (Self.agendaDays - 1)]
            case .day, .threeDays, .week: [days(from: day).first ?? day, days(from: day).last ?? day]
            }
        }
        for month in Set(around.map(\.firstOfMonth)) where asked.insert(month).inserted {
            if months[month] == nil, let kept = try? Data(contentsOf: file("\(month).json")) { months[month] = try? JSONDecoder().decode(CalendarMonth.self, from: kept) }
            Task {
                guard let loaded = try? await client.page(base + "mes?fecha=\(month)") else { return }
                source = loaded
                activity.loaded(loaded)
                guard let page = CalendarMonth(loaded.html, base: base) else { return }
                months[month] = page
                if let kept = try? JSONEncoder().encode(page) { write(kept, "\(month).json") }
            }
        }
    }

    private func file(_ kind: String) -> URL {
        cache.appendingPathComponent(base.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "_" }.joined() + "." + kind)
    }

    private func write(_ data: Data, _ kind: String) {
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? data.write(to: file(kind), options: .atomic)
    }

    // --- Moving around ---

    public func show(_ mode: CalendarAddress.Mode, _ day: Day? = nil) {
        if mode == self.mode { return go(to: day ?? self.day) }
        self.mode = mode
        defaults.set(mode.rawValue, forKey: Self.modeKey)
        // The page on screen becomes the one for this day in the new view.
        anchor = (day ?? self.day, page)
        self.day = anchor.day
    }

    public func move(_ direction: Int) { select(page: page + direction) }

    public func select(page: Int) {
        guard page != self.page, Self.pages.contains(page) else { return }
        self.page = page
        day = day(at: page)
    }

    /// Goes to the page with `day` if it's the next or the previous one; if not, the page on screen becomes it.
    public func go(to day: Day) {
        let away: Int? = switch mode {
        case .summary: 0
        case .month: (day.year * 12 + day.month) - (self.day.year * 12 + self.day.month)
        case .week: (day.monday.number - self.day.monday.number) / 7
        case .day, .threeDays, .agenda: (day.number - self.day.number).isMultiple(of: step) ? (day.number - self.day.number) / step : nil
        }
        if let away, abs(away) == 1, Self.pages.contains(page + away) { page += away }
        anchor = (day, page)
        self.day = day
    }

    /// The day a page is opened on: the same weekday, or day of the month.
    public func day(at page: Int) -> Day {
        let away = page - anchor.page
        return switch mode {
        case .summary: anchor.day
        case .month: anchor.day.adding(months: away)
        case .day, .threeDays, .week, .agenda: anchor.day + away * step
        }
    }

    private var step: Int { mode == .day ? 1 : mode == .threeDays ? 3 : 7 }

    // --- What's on screen ---

    /// The days of a grid.
    public var days: [Day] { days(from: day) }

    public func days(from day: Day) -> [Day] {
        switch mode {
        case .day: [day]
        case .threeDays: (0..<3).map { day + $0 }
        default: (0..<7).map { day.monday + $0 }
        }
    }

    public var visible: [CalendarEvent] {
        var seen: Set<String> = []
        return events.filter { !hiddenKinds.contains($0.kind) } + months.values.flatMap(\.holidays).filter { seen.insert($0.id).inserted }
    }

    /// The types that can be hidden.
    public var kinds: [String] {
        Set(events.filter(\.isSchedule).map(\.kind)).sorted { $0.compare($1, locale: Locale(identifier: "es")) == .orderedAscending }
            + (events.contains { !$0.isSchedule } ? [CalendarEvent.other] : [])
    }

    public func toggle(kind: String) {
        if hiddenKinds.remove(kind) == nil { hiddenKinds.insert(kind) }
        defaults.set(hiddenKinds.sorted(), forKey: Self.hiddenKey)
    }

    public struct Group: Identifiable, Sendable {
        public let day: Day
        public let events: [CalendarEvent]
        public var id: Day { day }
    }

    /// The week from `day`, one day after the other.
    public var agenda: [Group] { agenda(from: day) }

    public func agenda(from day: Day) -> [Group] {
        let last = day + (Self.agendaDays - 1)
        let near = visible.filter { $0.overlaps(day, last) }
        return (0..<Self.agendaDays).map { day + $0 }.compactMap { day in
            let here = near.filter { $0.occurs(on: day) }.sorted { $0.isAllDay != $1.isAllDay ? $0.isAllDay : $0.start < $1.start }
            return here.isEmpty ? nil : Group(day: day, events: here)
        }
    }

    /// Like the site: only events added by hand, without classes or holidays.
    public func summary(today: Day = .today()) -> [Group] {
        let from = showsPast ? Day(today.year, 1, 1) : today
        let shown = events.filter { !$0.isSchedule && $0.kind != CalendarEvent.holiday && $0.lastDay >= from }
        return Dictionary(grouping: shown, by: \.firstDay).sorted { $0.key < $1.key }.map { Group(day: $0.key, events: $0.value) }
    }

    private var month: CalendarMonth? { months[day.firstOfMonth] ?? months.values.first }
    public var extraTabs: [Link] { month?.extraTabs ?? [] }
    /// Adds an event on `day`.
    public var addEvent: Link? { month?.addEvent.map { Link($0.label, SiteURL.adding($0.url.before("?"), [("fecha", "\(day)")])) } }
    public var webURL: String { mode == .summary ? base + "resumen" : base + "\(mode.rawValue)?fecha=\(day)" }

    // --- Constants ---

    public nonisolated static let agendaDays = 7
    public nonisolated static let pages = 0...2000
    private static let modeKey = "calendar_mode"
    private static let hiddenKey = "calendar_hidden_kinds"
    // A course's calendar is called "FI2002-1 Electromagnetismo".
    private static let code = Pattern("^[A-Z]+\\d\\w*-\\d+\\s+")
}

/// Dates as the app writes them.
public struct DateTexts: Sendable {
    private let locale: Locale
    private let dayPattern: String
    private let today: Day

    /// `dayPattern` is a whole day's, "EEEE d 'de' MMMM".
    public init(_ locale: Locale, dayPattern: String, today: Day = .today()) {
        self.locale = locale
        self.dayPattern = dayPattern
        self.today = today
    }

    private static let utc = TimeZone(identifier: "UTC")!

    public func text(_ day: Day, _ pattern: String) -> String {
        let format = DateFormatter()
        format.locale = locale
        format.timeZone = Self.utc
        format.dateFormat = pattern
        return format.string(from: day.start(in: Self.utc))
    }

    public func title(_ day: Day) -> String { text(day, dayPattern).capitalizedFirst }
    /// "Lun".
    public func weekday(_ day: Day) -> String { text(day, "EEE").replacingOccurrences(of: ".", with: "").capitalizedFirst }
    public func weekdayInFull(_ day: Day) -> String { text(day, "EEEE").capitalizedFirst }
    public func month(_ day: Day) -> String { text(day, "LLLL yyyy").capitalizedFirst }
    public func short(_ day: Day) -> String { text(day, "d MMM").replacingOccurrences(of: ".", with: "") }
    /// With the year, for what may be far away.
    public func full(_ day: Day) -> String { title(day) + year(day) }

    private func year(_ day: Day) -> String { day.year == today.year ? "" : " \(day.year)" }

    /// What `mode` shows around `day`; `week` can add to a week's days.
    public func period(_ mode: CalendarAddress.Mode, _ day: Day, summary: String, week: (String) -> String = { $0 }) -> String {
        switch mode {
        case .summary: summary
        case .day: full(day)
        case .week: week(range(day.monday, day.monday + 6) + year(day))
        case .threeDays: range(day, day + 2) + year(day)
        case .agenda: range(day, day + (CalendarModel.agendaDays - 1)) + year(day)
        case .month: month(day)
        }
    }

    private func range(_ from: Day, _ to: Day) -> String { "\(short(from)) – \(short(to))" }
}
