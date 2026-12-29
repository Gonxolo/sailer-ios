import XCTest
@testable import SailerKit

/// A site that answers what it's told, and writes down what it's asked.
final class FakeSite: SiteRequests, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [String]] = [:]
    private var sentForms: [(url: String, fields: [FormValue])] = []
    private var askedURLs: [String] = []

    var sent: [(url: String, fields: [FormValue])] { lock.withLock { sentForms } }
    var asked: [String] { lock.withLock { askedURLs } }

    /// Answers `html` at `url`; with several, one each time, and then the last one.
    func answer(_ url: String, _ html: String...) { lock.withLock { answers[url] = html } }

    private func next(_ url: String, _ post: [FormValue]?) throws -> String {
        try lock.withLock {
            askedURLs.append(url)
            if let post { sentForms.append((url, post)) }
            guard let left = answers[url], let first = left.first else { throw SiteError.network }
            if left.count > 1 { answers[url] = Array(left.dropFirst()) }
            if first == "login" { throw SiteError.notLoggedIn }
            return first
        }
    }

    func page(_ url: String, post: [FormValue]?, isMultipart: Bool) async throws -> SiteClient.Page { .init(url: url.before("#"), html: try next(url.before("#"), post)) }
    func call(_ url: String, post: Bool) async throws -> String { try next(url, post ? [] : nil) }
    func upload(_ url: String, _ file: SiteClient.Upload) async throws -> String { try next(url, [FormValue("file", file.name)]) }
}

@MainActor
final class FakeHost: PageHost {
    var said: [String] = []
    var expired = 0
    var notNative: [String] = []
    var saved: [String] = []

    func text(_ key: String, _ arguments: [CVarArg]) -> String { ([key] + arguments.map { "\($0)" }).joined(separator: " ") }
    func say(_ text: String) { said.append(text) }
    func sessionExpired() { expired += 1 }
    func page(_ page: PageModel, isNotNative url: String) { notNative.append(url) }
    func page(_ page: PageModel, leadsOutside url: String) {}
    func page(_ page: PageModel, saved url: String) { saved.append(url) }
}

@MainActor
final class PageModelTest: XCTestCase {
    private let course = "https://www.u-cursos.cl/ingenieria/2026/1/XX1001/1/"
    private let site = FakeSite()
    private let host = FakeHost()
    private let activity = SiteActivity()

    private func html(_ module: String, _ body: String) -> String { "<html><body class=\"logeado\"><div id=\"body\" class=\"ucursos \(module) focus\">\(body)</div></body></html>" }
    private func model(_ path: String) -> PageModel { PageModel(course + path, client: site, activity: activity, host: host) }

    private func list(_ names: [String], next: String? = nil) -> String {
        html("enlaces", "<ul>" + names.map { "<li><a href=\"detalle?id=\($0)\">\($0)</a></li>" }.joined() + "</ul>"
            + (next.map { "<ul class=\"paginas\"><li class=\"siguiente\"><a href=\"\($0)\">»</a></li></ul>" } ?? ""))
    }

    private func titles(_ page: PageModel) -> [String] { page.rows.compactMap { $0.block.item?.title } }

    private func wait(_ what: () -> Bool) async throws {
        for _ in 0..<200 where !what() { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertTrue(what(), "it never happened")
    }

    func testLongListsGoOnAndComeBackToWhereTheyWere() async throws {
        let url = course + "enlaces/"
        site.answer(url, list(["a", "b"], next: "?offset=1"))
        site.answer(url + "?offset=1", list(["b", "c"]))
        let page = model("enlaces/")
        await page.appear()
        XCTAssertEqual(["a", "b"], titles(page))
        XCTAssertTrue(page.hasMore)
        page.loadMore()
        try await wait { titles(page).count == 3 }
        XCTAssertEqual(["a", "b", "c"], titles(page))
        XCTAssertFalse(page.hasMore)
        XCTAssertEqual(page.rows.count, Set(page.rows.map(\.id)).count)

        page.position = page.rows.last { $0.block.item?.title == "c" }?.id
        await page.reload()
        XCTAssertEqual(["a", "b", "c"], titles(page))
        page.position = page.rows.first?.id
        await page.reload()
        XCTAssertEqual(["a", "b"], titles(page))
    }

    func testFiltering() async {
        site.answer(course + "enlaces/", list(["Álgebra", "Cálculo"], next: "?offset=1"))
        let page = model("enlaces/")
        await page.appear()
        page.filter = "algebra"
        XCTAssertEqual(["Álgebra"], titles(page))
        XCTAssertFalse(page.hasMore)
        page.filter = "zzz"
        XCTAssertEqual([.empty("page_filter_empty")], page.rows.map(\.block))
        page.filter = ""
        XCTAssertEqual(2, titles(page).count)
    }

    func testAFailureKeepsWhatWasOnScreen() async {
        let url = course + "enlaces/"
        let page = model("enlaces/")
        await page.appear()
        XCTAssertEqual("page_error_network", page.failure)
        XCTAssertFalse(page.isLoading)
        site.answer(url, list(["a"]), "login")
        await page.reload()
        XCTAssertNil(page.failure)
        await page.reload()
        XCTAssertEqual(1, host.expired)
        XCTAssertEqual(["a"], titles(page))
    }

    func testItWaitsForTheSession() async {
        site.answer(course + "enlaces/", "login", list(["a"]))
        let page = model("enlaces/")
        await page.appear()
        XCTAssertEqual(1, host.expired)
        XCTAssertEqual("page_error_session", page.failure)
        await page.appear()
        XCTAssertNil(page.failure)
        XCTAssertEqual(["a"], titles(page))
    }

    func testItLoadsAgainOnlyOnceSomethingWasSaved() async {
        site.answer(course + "enlaces/", list(["a"]), list(["a", "b"]))
        let page = model("enlaces/")
        await page.appear()
        await page.appear()
        XCTAssertEqual(1, site.asked.count)
        activity.saved()
        await page.appear()
        XCTAssertEqual(["a", "b"], titles(page))
    }

    func testPagesWithoutANativeVersion() async {
        site.answer(course + "enlaces/", html("enlaces", ""))
        await model("enlaces/").appear()
        XCTAssertEqual([course + "enlaces/"], host.notNative)
    }

    private func message(_ id: Int, _ parent: Int?) -> String {
        let up = parent.map { "<ul class=\"menu\"><li><a href=\"#mensaje_\($0)\">Padre</a></li></ul>" } ?? ""
        return "<div id=\"mensaje_\(id)\" class=\"msg \(parent == nil ? "raiz" : "hijo")\"><div class=\"texto\"><span class=\"ta\">n\(id)</span>\(up)</div></div>"
    }

    func testRepliesFold() async throws {
        let url = course + "foro/?id_mensaje=10"
        site.answer(url, html("foro", "<div id=\"raiz_10\"><h1>Hola</h1>" + message(10, nil) + message(11, 10) + message(12, 11) + message(13, 10) + "</div>"))
        let page = model("foro/?id_mensaje=10")
        await page.appear()
        func ids() -> [String] { page.rows.compactMap { $0.block.post?.id } }
        XCTAssertEqual(["10", "11", "12", "13"], ids())
        XCTAssertEqual([0, 1, 0, 0], page.rows.map { $0.thread?.replies })
        XCTAssertEqual([false, true, false, false], page.rows.map { $0.thread?.leadsDown })
        let second = try XCTUnwrap(page.rows[1].block.post)
        page.toggleReplies(to: second)
        XCTAssertEqual(["10", "11", "13"], ids())
        XCTAssertEqual(true, page.rows[1].thread?.isFolded)
        page.toggleReplies(to: second)
        XCTAssertEqual(4, ids().count)
    }

    private let form = "<form method=\"post\" action=\"guardar\"><table><tr><th>Título</th><td><input type=\"text\" name=\"t\" class=\"required\" value=\"\"></td></tr></table><input type=\"submit\" value=\"Guardar\"></form>"

    func testAFormSentBackSaysWhy() async throws {
        let url = course + "enlaces/editar"
        site.answer(url, html("enlaces", form))
        site.answer(course + "enlaces/guardar", html("enlaces", "<div class=\"alert wrong\">Falta <b>algo</b></div>" + form), list(["a"]))
        let page = model("enlaces/editar")
        await page.appear()
        let model = try XCTUnwrap(page.form)
        let title = try XCTUnwrap(model.state.form.fields.first { $0.name == "t" })
        model.state[title] = "Uno"
        XCTAssertTrue(page.hasChanges)
        await page.send(model, model.state.form.submits[0])
        XCTAssertNotNil(page.alert)
        XCTAssertTrue(page.form === model, "what was written is still there")
        XCTAssertEqual(0, activity.changes)

        page.alert = nil
        await page.send(model, model.state.form.submits[0])
        XCTAssertNil(page.alert)
        XCTAssertEqual([course + "enlaces/guardar"], host.saved)
        XCTAssertEqual(["form_saved"], host.said)
        XCTAssertEqual(["t=Uno", "t=Uno"], site.sent.map { $0.fields.plain.first { $0.hasPrefix("t=") } })
    }

    private func roster(_ states: [String: Int]) -> String {
        let rows = states.sorted { $0.key < $1.key }.map { name, state in
            "<tr id=\"a\(name)\"><td class=\"nombre\"><h1>\(name)</h1></td>" + ["", "ok", "warn", "wrong", "info"].enumerated().map { i, tone in
                "<td class=\"tipos \(tone)\"><input type=\"radio\" name=\"asistencias[\(name)]\" \(i == state ? "checked=\"checked\"" : "") value=\"\(i)\"><div class=\"only-movil\">E\(i)</div></td>"
            }.joined() + "</tr>"
        }.joined()
        return html("asistencias2", "<form method=\"post\"><input type=\"hidden\" name=\"accion\" value=\"guardar\"><table id=\"asistencia\"><thead><tr><th>Persona</th></tr></thead><tbody>\(rows)</tbody></table><input type=\"submit\" value=\"Guardar\"></form>")
    }

    func testARosterIsSavedOverWhatOthersSaved() async throws {
        let url = course + "asistencias2/asistencia?id=1"
        // First seen; meanwhile someone marked Beto; answer to saving; as it stays.
        site.answer(url, roster(["Ana": 0, "Beto": 0]), roster(["Ana": 0, "Beto": 2]), "<body class=\"logeado\"></body>", roster(["Ana": 1, "Beto": 2]))
        let page = model("asistencias2/asistencia?id=1")
        await page.appear()
        let ana = try XCTUnwrap(page.entries.first?.state)
        page.roster?[.choice(ana)] = "1"
        page.reviewRoster()
        XCTAssertEqual("Ana: E0 → E1", page.rosterSummary)
        await page.saveRoster()
        XCTAssertNil(page.alert)
        XCTAssertEqual(["accion=guardar", "asistencias[Ana]=1", "asistencias[Beto]=2"], site.sent.single.fields.plain)
        XCTAssertFalse(page.hasChanges)
        XCTAssertEqual(["form_saved"], host.said)
    }

    func testARosterTheSiteDidNotSaveSaysWho() async throws {
        site.answer(course + "asistencias2/asistencia?id=1", roster(["Ana": 0, "Beto": 0]))
        let page = model("asistencias2/asistencia?id=1")
        await page.appear()
        page.roster?[.choice(try XCTUnwrap(page.entries.first?.state))] = "1"
        await page.saveRoster()
        XCTAssertEqual("roster_not_saved Ana", page.alert)
        XCTAssertTrue(page.hasChanges)
    }

    func testMarkingEveryoneCanBeUndone() async throws {
        site.answer(course + "asistencias2/asistencia?id=1", roster(["Ana": 0, "Beto": 3]))
        let page = model("asistencias2/asistencia?id=1")
        await page.appear()
        let present = try XCTUnwrap(page.roster?.roster.states.first { $0.tone == .ok })
        let before = page.markAll(present)
        XCTAssertEqual([0, 2, 0, 0, 0], page.roster?.tally(page.entries).map(\.count))
        page.roster = before
        XCTAssertFalse(page.hasChanges)
    }
}

@MainActor
final class CalendarModelTest: XCTestCase {
    private let base = "https://www.u-cursos.cl/usuario/0a/horario/"
    private let site = FakeSite()
    private let host = FakeHost()
    private let activity = SiteActivity()
    private let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    override func tearDown() async throws { try? FileManager.default.removeItem(at: cache) }

    private func model(_ path: String = "semana?fecha=2026-05-06") -> CalendarModel {
        CalendarModel(CalendarAddress(base + path)!, client: site, activity: activity, host: host, cache: cache, defaults: defaults)
    }

    private let events = """
        BEGIN:VCALENDAR\r\nX-WR-TIMEZONE:America/Santiago\r\n\
        BEGIN:VEVENT\r\nUID:1\r\nDTSTART:20260504T130000Z\r\nDTEND:20260504T140000Z\r\nIMAGE:https://static.u-cursos.cl/images/cargos/a.svg\r\nSUMMARY:Cátedra - Curso\r\nEND:VEVENT\r\n\
        BEGIN:VEVENT\r\nUID:2\r\nDTSTART:20260506T130000Z\r\nDTEND:20260506T140000Z\r\nSUMMARY:Control - Curso\r\nEND:VEVENT\r\nEND:VCALENDAR
        """

    func testItOpensFromWhatWasKept() async {
        site.answer(base + "ical", events)
        site.answer(base + "mes?fecha=2026-05-01", "<table id=\"calendario\"><tr><td><a href=\"dia?fecha=2026-05-05\">5</a><ul><li class=\"amost warn\">Feriado</li></ul></td></tr></table>")
        let first = model()
        await first.appear()
        XCTAssertEqual([4, 5, 6, 7, 8, 9, 10], first.days.map(\.day))
        for _ in 0..<200 where first.visible.count < 3 { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(["Curso", "Control", "Feriado"], first.visible.map(\.title))

        let second = model()
        XCTAssertTrue(second.isLoaded)
        XCTAssertEqual(3, second.visible.count)
        site.answer(base + "ical")
        await second.appear()
        XCTAssertEqual(["calendar_error_network"], host.said)
        XCTAssertEqual(3, second.visible.count)
    }

    func testFiltersAndLists() async {
        site.answer(base + "ical", events)
        let calendar = model("agenda?fecha=2026-05-04")
        await calendar.appear()
        XCTAssertEqual(["Cátedra", CalendarEvent.other], calendar.kinds)
        XCTAssertEqual([Day(2026, 5, 4), Day(2026, 5, 6)], calendar.agenda.map(\.day))
        calendar.toggle(kind: "Cátedra")
        XCTAssertEqual([Day(2026, 5, 6)], calendar.agenda.map(\.day))
        XCTAssertEqual(["Cátedra"], model().hiddenKinds)
        XCTAssertEqual(["Control"], calendar.summary(today: Day(2026, 5, 1)).flatMap(\.events).map(\.title))
        XCTAssertTrue(calendar.summary(today: Day(2026, 5, 7)).isEmpty)
        calendar.show(.month)
        calendar.move(1)
        XCTAssertEqual(Day(2026, 6, 4), calendar.day)
        XCTAssertEqual(base + "mes?fecha=2026-06-04", calendar.webURL)
    }

    func testSwipingThroughPeriods() {
        let calendar = model("semana?fecha=2026-12-30")
        let first = calendar.page
        calendar.select(page: first + 1)
        XCTAssertEqual(Day(2027, 1, 6), calendar.day)
        XCTAssertEqual(Day(2026, 12, 23), calendar.day(at: first - 1))
        // The week before slides; one far away takes the page's place.
        calendar.go(to: Day(2026, 12, 29))
        XCTAssertEqual(first, calendar.page)
        XCTAssertEqual(Day(2027, 1, 5), calendar.day(at: first + 1))
        calendar.go(to: Day(2027, 3, 31))
        XCTAssertEqual(first, calendar.page)
        XCTAssertEqual(Day(2027, 3, 31), calendar.day)

        // A short month doesn't change the day of the ones after it.
        calendar.show(.month)
        calendar.move(1)
        XCTAssertEqual(Day(2027, 4, 30), calendar.day)
        calendar.move(1)
        XCTAssertEqual(Day(2027, 5, 31), calendar.day)

        calendar.show(.threeDays)
        calendar.move(-1)
        XCTAssertEqual(Day(2027, 5, 28), calendar.day)
        let page = calendar.page
        calendar.go(to: Day(2027, 5, 29))
        XCTAssertEqual(page, calendar.page)
        XCTAssertEqual([29, 30, 31], calendar.days.map(\.day))
        calendar.select(page: CalendarModel.pages.upperBound + 1)
        XCTAssertEqual(page, calendar.page)
    }

    func testDatesAreWrittenInTheAppsLanguage() {
        let texts = DateTexts(Locale(identifier: "es"), dayPattern: "EEEE d 'de' MMMM", today: Day(2026, 12, 24))
        XCTAssertEqual("Jueves 24 de diciembre", texts.full(Day(2026, 12, 24)))
        XCTAssertEqual("Viernes 1 de enero 2027", texts.full(Day(2027, 1, 1)))
        XCTAssertEqual("21 dic – 27 dic", texts.period(.week, Day(2026, 12, 24), summary: ""))
        XCTAssertEqual("Semana 2 · 21 dic – 27 dic", texts.period(.week, Day(2026, 12, 24), summary: "") { "Semana 2 · \($0)" })
        XCTAssertEqual("Diciembre 2026", texts.month(Day(2026, 12, 24)))
        XCTAssertEqual("Jue", texts.weekday(Day(2026, 12, 24)))
    }
}

final class AttendanceTest: XCTestCase {
    func testACodeInFrontOfTheCameraCountsOnce() {
        var reader = Attendance.Reader()
        XCTAssertEqual(.code("0a1b"), reader.read(" ucampus0a1b ", now: 10, isBusy: false))
        XCTAssertNil(reader.read("0a1b", now: 12, isBusy: false))
        // Still in sight since then.
        XCTAssertNil(reader.read("0a1b", now: 14, isBusy: false))
        XCTAssertEqual(.code("0a1b"), reader.read("0a1b", now: 17.5, isBusy: false))
        XCTAssertNil(reader.read("ff", now: 18, isBusy: true))
        XCTAssertEqual(.wrong, reader.read("https://a.cl/", now: 19, isBusy: false))
    }

    func testWhatThePageAnswers() {
        XCTAssertNil(Attendance.students("null"))
        let students = Attendance.students(#"{"students":[{"id":"0a","name":"Ana","photo":"https://a.cl/a.jpg","sent":true},{"id":"0b","name":"Beto","photo":"","sent":false}]}"#)
        XCTAssertEqual([true, false], students?.map(\.isSent))
        XCTAssertEqual(["https://a.cl/a.jpg", nil], students?.map(\.photo))
        XCTAssertEqual(.again("Ana"), Attendance.Result(#"{"status":"again","name":" Ana "}"#))
        XCTAssertNil(Attendance.Result("null"))
    }
}
