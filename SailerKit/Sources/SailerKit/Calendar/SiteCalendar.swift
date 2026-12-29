import Foundation

/// The address of one of the site's calendars, in one of its views.
public struct CalendarAddress: Hashable, Sendable {
    /// The site's own names for its views, as in its URLs.
    public enum Mode: String, CaseIterable, Sendable {
        case summary = "resumen", agenda, day = "dia", threeDays = "tres_dias", week = "semana", month = "mes"

        public var isGrid: Bool { self == .day || self == .threeDays || self == .week }
    }

    /// `https://www.u-cursos.cl/usuario/<id>/horario/`.
    public let base: String
    /// A person's Horario; not a course's or an institution's Calendario.
    public let isPersonal: Bool
    public let mode: Mode?
    public let day: Day?

    // Not an event's own page (`calendario/o/<id>`) or the other tabs.
    private static let path = Pattern("^(/usuario/[^/]+/horario/|/.+/calendario(?:_institucion)?/)(resumen|agenda|dia|tres_dias|semana|mes)?/?$")

    public init?(_ url: String) {
        guard var path = SiteRoutes.path(url) else { return nil }
        if path.hasSuffix("/horario") || path.hasSuffix("/calendario") || path.hasSuffix("/calendario_institucion") { path += "/" }
        guard let found = Self.path.find(path) else { return nil }
        base = "https://" + (SiteURL.host(url) ?? "") + found[1]
        isPersonal = found[1].hasPrefix("/usuario/")
        mode = Mode(rawValue: found[2])
        day = SiteURL.query(url, "fecha").flatMap { Day($0) }
    }

    /// The same view on the site.
    public func web(_ mode: Mode, _ day: Day) -> String { mode == .summary ? base + "resumen" : base + "\(mode.rawValue)?fecha=\(day)" }
    public var export: String { base + "ical" }
    public func month(_ day: Day) -> String { base + "mes?fecha=\(day.firstOfMonth)" }
}

/// What only the site's own month page shows: holidays, whether "Agregar Evento"
/// is offered, and the calendar's other tabs (Configuración, Coordinador).
public struct CalendarMonth: Hashable, Sendable, Codable {
    public var holidays: [CalendarEvent]
    public var addEvent: Link?
    public var extraTabs: [Link]

    /// Each day is `<a href="dia?fecha=..." class="dia">..</a><ul>..</ul>`, holidays being `<li class="amost warn">name</li>` (sic) in that list.
    /// Nil if it isn't a calendar: a logged-out page.
    public init?(_ html: String, base: String) {
        let doc = readHTML(html, base)
        guard doc.first("#calendario") != nil else { return nil }
        var found: [CalendarEvent] = []
        for a in doc.all("a[href^=dia?fecha=]") {
            guard let day = Day(String(a["href"].after("fecha=").prefix(10))), let list = a.next(), list.tag == "ul" else { continue }
            for li in list.all("li.amost.warn, li.almost.warn") {
                let name = PageParser.text(li)
                let id = "holiday|\(day)|\(name)"
                if name.isEmpty || found.contains(where: { $0.id == id }) { continue }
                found.append(CalendarEvent(id: id, start: Moment(day), end: Moment(day), isAllDay: true, kind: CalendarEvent.holiday, title: name))
            }
        }
        holidays = found
        addEvent = doc.first("a.boton[href^=evento]").map { Link(PageParser.text($0), $0.address("href")) }
        let views = CalendarAddress.Mode.allCases.map { "/" + $0.rawValue }
        extraTabs = (doc.first("ul.modulo")?.all("a[href]") ?? []).filter { a in
            let path = (SiteRoutes.path(a.address("href")) ?? "").withoutTrailingSlash
            return !views.contains { path.hasSuffix($0) }
        }.map { Link(PageParser.text($0), $0.address("href")) }
    }
}

/// Where a day's events go in a grid of hours.
public struct DayLayout: Sendable {
    public struct Place: Hashable, Sendable {
        public let event: CalendarEvent
        /// In minutes since the day's midnight.
        public let from: Int
        public let to: Int
        /// Events at the same time share the width, as columns.
        public let column: Int
        public let columns: Int
    }

    public let day: Day
    public let allDay: [CalendarEvent]
    public let timed: [Place]

    public init(_ day: Day, _ events: [CalendarEvent]) {
        self.day = day
        let here = events.filter { $0.occurs(on: day) }
        allDay = here.filter(\.isAllDay)
        let sorted = here.filter { !$0.isAllDay }.sorted { $0.start == $1.start ? $0.end > $1.end : $0.start < $1.start }
        var clusters: [[CalendarEvent]] = []
        var end: Moment?
        for event in sorted {
            if let until = end, event.start < until {
                clusters[clusters.count - 1].append(event)
                end = max(until, event.end)
            } else {
                clusters.append([event])
                end = event.end
            }
        }
        timed = clusters.flatMap { cluster -> [Place] in
            var ends: [Moment] = []
            let columns = cluster.map { event -> Int in
                if let free = ends.firstIndex(where: { $0 <= event.start }) {
                    ends[free] = event.end
                    return free
                }
                ends.append(event.end)
                return ends.count - 1
            }
            return zip(cluster, columns).map { event, column in
                Place(event: event, from: event.start.day < day ? 0 : event.start.minute, to: event.end.day > day ? 24 * 60 : event.end.minute, column: column, columns: ends.count)
            }
        }
    }

    /// The hours to show for `events` in the days `from` - `to`: at least 8 to 19.
    public static func hours(_ events: [CalendarEvent], _ from: Day, _ to: Day) -> Range<Int> {
        let timed = events.filter { !$0.isAllDay && $0.overlaps(from, to) }
        let first = timed.map { $0.firstDay < from ? 0 : $0.start.minute / 60 }.min() ?? 8
        let last = timed.map { $0.lastDay > to || $0.end.day > $0.firstDay ? 24 : ($0.end.minute + 59) / 60 }.max() ?? 19
        return min(first, 8)..<min(max(last, 19), 24)
    }
}
