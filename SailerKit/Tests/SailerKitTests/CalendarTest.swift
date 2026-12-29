import XCTest
@testable import SailerKit

/// The calendars are written as the site does; what's in them is made up.
final class CalendarTest: XCTestCase {
    private func calendar(_ events: String...) -> ICalendar {
        ICalendar("BEGIN:VCALENDAR\r\nX-WR-CALNAME:Ana - U-Cursos\r\nX-WR-TIMEZONE:America/Santiago\r\n" + events.map { "BEGIN:VEVENT\r\n\($0)\r\nEND:VEVENT\r\n" }.joined() + "END:VCALENDAR\r\n")
    }

    func testClassesAndAddedEvents() {
        let read = calendar(
            "UID:1\r\nDTSTART:20260330T131500Z\r\nDTEND:20260330T144500Z\r\nIMAGE;VALUE=URI:https://static.u-cursos.cl/images/cargos/alumno.svg\r\nURL:https://www.u-cursos.cl/ingenieria/2026/1/XX1001/2/\r\nSUMMARY:Cátedra - Curso - Uno\\nB01$1 \r\n B02",
            "UID:2\r\nDTSTART;VALUE=DATE:20260402Z\r\nDTEND;VALUE=DATE:20260403Z\r\nSUMMARY:Asado - fin de mes - Comunidad"
        )
        XCTAssertEqual("Ana", read.name)
        let (lecture, party) = pair(read.events)
        // UTC-3 until April.
        XCTAssertEqual("2026-03-30T10:15", "\(lecture.start)")
        XCTAssertEqual("11:45", lecture.end.time)
        XCTAssertEqual(["Cátedra", "Curso - Uno", "B01, B02", "XX1001"], [lecture.kind, lecture.title, lecture.rooms, lecture.courseCode])
        XCTAssertEqual("https://www.u-cursos.cl/ingenieria/2026/1/XX1001/2/", lecture.courseURL)
        XCTAssertEqual([CalendarEvent.other, "Asado - fin de mes", "Comunidad"], [party.kind, party.title, party.source])
        XCTAssertTrue(party.isAllDay && party.occurs(on: Day(2026, 4, 3)) && !party.occurs(on: Day(2026, 4, 4)))
        XCTAssertFalse(party.isSchedule)
    }

    func testRepeatedEvents() {
        func days(_ rule: String) -> [String] { calendar("UID:1\r\nDTSTART:20260504T130000Z\r\nDTEND:20260504T140000Z\r\nSUMMARY:X\r\nRRULE:\(rule)").events.map { "\($0.start.day)" } }
        XCTAssertEqual(["2026-05-04", "2026-05-06", "2026-05-11"], days("FREQ=WEEKLY;COUNT=3;BYDAY=WE,MO"))
        XCTAssertEqual(["2026-05-04", "2026-05-18"], days("FREQ=WEEKLY;INTERVAL=2;UNTIL=20260531T000000Z"))
        XCTAssertEqual(["2026-05-04", "2026-05-05"], days("FREQ=DAILY;COUNT=2"))
        XCTAssertEqual(["2026-05-04"], days("FREQ=YEARLY"))
    }

    func testAMidnightEndIsTheSameDay() {
        let event = calendar("UID:1\r\nDTSTART:20260504T230000Z\r\nDTEND:20260505T040000Z\r\nSUMMARY:X").events.single
        XCTAssertEqual("2026-05-05T00:00", "\(event.end)")
        XCTAssertFalse(event.occurs(on: Day(2026, 5, 5)))
    }

    func testAddresses() {
        let own = "https://www.u-cursos.cl/usuario/0a/horario/"
        let week = CalendarAddress(own + "semana?fecha=2026-05-04")
        XCTAssertEqual(own, week?.base)
        XCTAssertEqual(true, week?.isPersonal)
        XCTAssertEqual(.week, week?.mode)
        XCTAssertEqual(Day(2026, 5, 4), week?.day)
        let course = "https://www.u-cursos.cl/ingenieria/2026/1/XX1001/2/calendario"
        XCTAssertEqual(false, CalendarAddress(course)?.isPersonal)
        XCTAssertNil(CalendarAddress(course)?.mode)
        XCTAssertNil(CalendarAddress(course + "/o/12"))
        XCTAssertNil(CalendarAddress("https://example.com/usuario/0a/horario/"))
        XCTAssertEqual(course + "/mes?fecha=2026-05-04", CalendarAddress(course)?.web(.month, Day(2026, 5, 4)))
        XCTAssertEqual(course + "/mes?fecha=2026-05-01", CalendarAddress(course)?.month(Day(2026, 5, 4)))
    }

    func testMonthPage() throws {
        let base = "https://www.u-cursos.cl/usuario/0a/horario/"
        let month = try XCTUnwrap(CalendarMonth(#"""
            <ul class="modulo"><li><a href="semana">Semana</a></li><li><a href="mes">Mes</a></li><li><a href="config">Configuración</a></li></ul>
            <a class="boton" href="evento?fecha=1">Agregar Evento</a><table id="calendario"><tr>
            <td><a href="dia?fecha=2026-05-01" class="dia">1</a> <ul><li class="amost warn">Día del Trabajo</li><li><a href="o/1">Otro</a></li></ul></td>
            <td><a href="dia?fecha=2026-05-02" class="dia">2</a></td></tr></table>
            """#, base: base))
        XCTAssertEqual(["Día del Trabajo"], month.holidays.map(\.title))
        XCTAssertEqual(Day(2026, 5, 1), month.holidays.single.firstDay)
        XCTAssertEqual(Link("Agregar Evento", base + "evento?fecha=1"), month.addEvent)
        XCTAssertEqual([Link("Configuración", base + "config")], month.extraTabs)
        XCTAssertNil(CalendarMonth("<p>Entrar</p>", base: base))
    }

    func testEventsAtTheSameTimeShareTheWidth() {
        let day = Day(2026, 5, 4)
        func event(_ id: String, _ from: Int, _ to: Int) -> CalendarEvent {
            CalendarEvent(id: id, start: Moment(day, minute: from), end: Moment(day, minute: to), isAllDay: false, kind: "Cátedra", title: id)
        }
        let events = [event("a", 600, 700), event("b", 630, 660), event("c", 660, 720), event("d", 720, 1230)]
        let places = DayLayout(day, events).timed
        XCTAssertEqual(["a", "b", "c", "d"], places.map(\.event.id))
        XCTAssertEqual([0, 1, 1, 0], places.map(\.column))
        XCTAssertEqual([2, 2, 2, 1], places.map(\.columns))
        XCTAssertEqual(8..<21, DayLayout.hours(events, day, day))
        XCTAssertEqual(8..<19, DayLayout.hours([], day, day))
    }

    func testWeeksOfTheSemester() {
        let start = Day(2026, 8, 3)
        func block(_ day: Day, _ kind: String, _ course: String = "2026/2/AB1000/1") -> CalendarEvent {
            CalendarEvent(id: "\(day)\(kind)\(course)", start: Moment(day, minute: 600), end: Moment(day, minute: 720), isAllDay: false, kind: kind, title: "Curso", url: "https://www.u-cursos.cl/ingenieria/\(course)/")
        }
        // 17 weeks, two of them breaks, then two of exams; summer starts in the last one.
        let spring = (0...16).filter { $0 != 6 && $0 != 12 }.map { block(start + ($0 * 7 + 1), "Cátedra") }
            + [block(start + 35, "Control"), block(start + 119, "Examen"), block(start + 126, "Examen")]
        let summer = (18...23).map { block(start + $0 * 7, "Cátedra", "2026/3/CD2000/1") }
        let weeks = SemesterWeeks(spring + summer)
        XCTAssertEqual([nil, 1, 6, nil, 7, 15, nil, 1, 6, nil], [-1, 0, 5, 6, 7, 16, 17, 18, 23, 24].map { weeks.number(of: start + $0 * 7) })
        XCTAssertEqual(6, weeks.number(of: start + 41))
        // Another course's classes count too, up to 15 weeks; a lone exam doesn't.
        let both = SemesterWeeks(spring + (0...19).map { block(start + $0 * 7, "Cátedra", "2026/2/EF3000/1") })
        XCTAssertEqual([7, 15, nil], [6, 14, 15].map { both.number(of: start + $0 * 7) })
        XCTAssertNil(SemesterWeeks([block(start, "Examen")]).number(of: start))
    }

    func testDays() {
        XCTAssertEqual(4, Day(2026, 12, 24).weekday)
        XCTAssertEqual(Day(2026, 2, 28), Day(2026, 1, 31).adding(months: 1))
        XCTAssertNil(Day(checked: 2026, 2, 30))
    }
}
