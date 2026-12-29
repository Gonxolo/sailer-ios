/// One occurrence of an event in a u-cursos.cl calendar (a person's Horario or a
/// course's or community's Calendario), as `ICalendar` reads it from the site's own
/// iCal export, or a holiday read from its month page.
///
/// `kind` is what the site's filter checkboxes act on: a class type ("Cátedra",
/// "Auxiliar", "Control"...) for schedule blocks, `other` ("Otros Eventos") for
/// events added to a calendar by hand, or `holiday`.
public struct CalendarEvent: Hashable, Sendable, Identifiable, Codable {
    public var id: String
    public var start: Moment
    public var end: Moment
    public var isAllDay: Bool
    public var kind: String
    public var title: String
    public var rooms: String?
    /// The course or community it belongs to ("IQ2212-3", "COMCADCC-1 Estudiantes DCC").
    public var source: String?
    public var url: String?

    public static let other = "_eventos_"
    public static let holiday = "_feriado_"

    public var firstDay: Day { start.day }

    /// All-day events include their end date, as the site shows them; timed ones
    /// ending at midnight don't reach into the next day.
    public var lastDay: Day { isAllDay || end.minute != 0 ? end.day : max(end.day + -1, firstDay) }

    public func occurs(on day: Day) -> Bool { firstDay <= day && day <= lastDay }
    public func overlaps(_ from: Day, _ to: Day) -> Bool { lastDay >= from && firstDay <= to }

    public var isSchedule: Bool { kind != Self.other && kind != Self.holiday }

    // .../<institución>/<año>/<semestre>/<código>/<sección>/
    private static let course = Pattern("^https://[^/]+/[^/]+/\\d{4}/\\d+/([^/]+)/\\d+/")

    /// The course's page.
    public var courseURL: String? { url.flatMap(Self.course.find)?[0] }
    /// The course code alone ("IQ2212"), for narrow blocks.
    public var courseCode: String? { url.flatMap(Self.course.find)?[1] }
}
