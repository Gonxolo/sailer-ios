import XCTest
@testable import SailerKit

final class FormStateTest: XCTestCase {

    private let title = SiteForm.Text(name: "e[titulo]", label: "Título", isRequired: true)
    private let from = SiteForm.Date(name: "e[ini]", label: "Desde", isRequired: true)
    private let fromTime = SiteForm.Time(name: "e[hini]", label: "", value: "", isRequired: true)
    private let to = SiteForm.Date(name: "e[fin]", label: "Hasta", isRequired: true)
    private let toTime = SiteForm.Time(name: "e[hfin]", label: "", value: "", isRequired: true)
    private let allDay = SiteForm.Check(name: "e[todo]", label: "Todo el día", value: "1", isChecked: false, hidesTimes: true)
    private let repeats = SiteForm.Choice(name: "e[repetir]", label: "Repetir", options: [.init(value: "", label: "No"), .init(value: "+1 week", label: "Cada semana")], selected: "")
    private let until = SiteForm.Date(name: "e[repetir_hasta]", label: "Hasta")
    private let kind = SiteForm.Choice(name: "e[tipo]", label: "Tipo", options: [.init(value: "", label: ""), .init(value: "+", label: "Otro...")], selected: "", otherName: "tmp_e[tipo]")
    private let save = SiteForm.Submit(label: "Guardar", value: "Guardar")
    private var event: SiteForm {
        let parts: [FieldPart] = [title, from, fromTime, to, toTime, allDay, repeats, until, kind]
        return SiteForm(action: "https://www.u-cursos.cl/x", isMultipart: false, fields: [.hidden(.init(name: "csrf", value: "c"))] + parts.map(\.field), submits: [save])
    }

    func testEndFollowsStart() throws {
        var state = FormState(event)
        XCTAssertFalse(state.isChanged)
        state.setDate(from, Day(2026, 12, 24))
        XCTAssertEqual(Day(2026, 12, 24), state.date(to))
        // Midnight in Chile, in summer time.
        XCTAssertEqual("1798081200", state[from])
        state.setTime(fromTime, 8 * 60 + 30)
        XCTAssertEqual("08:30", state[fromTime])
        XCTAssertEqual("10:00", state[toTime])
        state.setDate(to, Day(2026, 12, 20))
        XCTAssertEqual(Day(2026, 12, 20), state.date(from))
        state.setTime(fromTime, 23 * 60 + 0)
        XCTAssertEqual("23:59", state[toTime])
        XCTAssertTrue(state.isChanged)
    }

    func testFieldsShowWhenTheyApply() throws {
        var state = FormState(event)
        XCTAssertFalse(state.isShown(repeats))
        state.setDate(from, Day(2026, 12, 24))
        XCTAssertTrue(state.isShown(repeats))
        XCTAssertFalse(state.isShown(until))
        state[repeats] = "+1 week"
        XCTAssertTrue(state.isShown(until))
        state.setDate(to, Day(2026, 12, 25))
        XCTAssertFalse(state.isShown(repeats) || state.isShown(until))
        XCTAssertTrue(state.encode(save).contains(FormValue("e[repetir]", "")))
        state[allDay] = "1"
        XCTAssertFalse(state.isShown(fromTime))
    }

    func testRequiredFields() throws {
        var state = FormState(event)
        XCTAssertEqual(([title, from, fromTime, to, toTime] as [FieldPart]).map(\.field), state.missing(save) { _ in false })
        state[title] = "Prueba"
        state.setDate(from, Day(2026, 12, 24))
        state[allDay] = "1"
        XCTAssertTrue(state.missing(save) { _ in false }.isEmpty)
    }

    func testOtherChoiceIsSentAsTheChoice() throws {
        var state = FormState(event)
        state[kind] = "+"
        state.setOther(kind, " Estudio ")
        let sent = state.encode(save)
        XCTAssertEqual(["Estudio"], sent.filter { $0.name == "e[tipo]" }.map { $0.value })
        XCTAssertTrue(sent.contains(FormValue("csrf", "c")))
        XCTAssertTrue(sent.contains(FormValue("e[repetir_hasta]", "0")))
        XCTAssertFalse(sent.contains { $0.name == "e[todo]" })
    }

    func testScheduledMail() throws {
        let ana = SiteForm.Recipient(name: "c[d][1]", value: "1", label: "Ana", role: "Estudiante", isChecked: false)
        let beto = SiteForm.Recipient(name: "c[d][2]", value: "1", label: "Beto", role: "Estudiante", isChecked: false)
        let people = SiteForm.Recipients(name: "", label: "Destinatarios", options: [ana, beto], isRequired: true)
        let attachments = SiteForm.File(name: "archivos[]", label: "Adjuntos")
        let day = SiteForm.Date(name: "c[fecha]", label: "Fecha de Envío", isRequired: true, group: "programar")
        let send = SiteForm.Submit(label: "Enviar", value: "Enviar")
        let schedule = SiteForm.Submit(label: "Programar", name: "programar", value: "1", group: "programar")
        var state = FormState(SiteForm(action: "https://www.u-cursos.cl/x", isMultipart: true, fields: [people.field, attachments.field, day.field], submits: [send, schedule]))
        XCTAssertEqual([people.field], state.missing(send) { _ in false })
        state.setChecked(beto, true)
        XCTAssertTrue(state.missing(send) { _ in false }.isEmpty)
        XCTAssertEqual(
            ["c[d][2]=1", "archivos[]=", "archivos[0]=a.pdf", "c[fecha]=0"],
            state.encode(send, files: [attachments: ["a.pdf"]]).plain
        )
        state.openGroups.insert("programar")
        XCTAssertEqual([day.field], state.missing(schedule) { _ in false })
        XCTAssertTrue(state.missing(send) { _ in false }.isEmpty)
        XCTAssertEqual(FormValue("programar", "1"), state.encode(schedule).last)
    }

    func testUploadAnswers() throws {
        XCTAssertEqual("tmp/a.pdf", FormState.uploadAnswer("\"tmp\\/a.pdf\""))
        XCTAssertEqual("a,b", FormState.uploadAnswer("[\"a\",\"b\"]"))
        XCTAssertNil(FormState.uploadAnswer("{\"error\":\"x\"}"))
        XCTAssertNil(FormState.uploadAnswer(""))
    }
}
