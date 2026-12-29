import XCTest
@testable import SailerKit

/// The markup is the site's; the people are made up.
final class RosterTest: XCTestCase {

    private let course = "https://www.u-cursos.cl/ingenieria/2026/1/XX1001/1/"

    private func page(_ body: String, _ path: String, _ module: String) -> SitePage {
        try! PageParser.parse(#"<html><body class="logeado"><div id="body" class="ucursos \#(module) focus">\#(body)</div></body></html>"#, course + path)
    }

    private func student(_ id: String, _ name: String, _ state: Int, comment: String = "", extra: String = "", type: String = "") -> String { #"""
        <tr class="\#(type)" id="a\#(id)"><td class="no-movil">1</td>
        <td class="nombre"><div class="objetoflex"><div class="cargo cargo-alumno"><img alt="X" class="photo foto chica" src="/f/\#(id).jpg" /></div>
          <div><h1><a href="historial?username=\#(id)">\#(name)</a> </h1><h2>1-9</h2></div></div></td>
        \#([("", "Sin Información"), ("ok", "Asistida"), ("warn", "Atraso"), ("wrong", "Inasistencia"), ("info", "Falta Justificada")].enumerated().map { i, it in
            #"<td class="tipos \#(it.0)"><input type="radio" name="asistencias[\#(id)]" \#(i == state ? "checked=\"checked\"" : "") value="\#(i)" class="as_\#(i)" /><div class="only-movil noprint">\#(it.1)</div></td>"#
        }.joined())
        <td class="comentario"><a href="javascript:comentario('x')"><span class="tooltip">Agregar Comentario</span></a>
          <div style="display: none"><textarea name="comentario[\#(id)][texto]" placeholder="Comentario">\#(comment)</textarea>
          <label><input type="checkbox" name="comentario[\#(id)][estado][1]" value="1" />Visible para el estudiante</label></div>\#(extra)</td>
        <td><span class="tiempo_rel"><span class="only-movil">12 Dic</span></span></td></tr>
"""# }

    private func attendance(_ rows: String, csrf: String = "c1") -> SitePage { page(
        #"""
<form method="post"><input type="hidden" name="csrf" value="\#(csrf)" /><input type="hidden" name="accion" value="guardar" />
           <table id="asistencia"><thead class="sticky no-movil"><tr><th>Nº</th><th>Persona</th></tr></thead><tbody>\#(rows)</tbody></table>
           <input type="submit" value="Guardar" /></form>
"""#, "asistencias2/asistencia?id=1", "asistencias2"
    ) }

    func testAttendanceSendsEveryone() throws {
        let page = attendance(student("a1", "Soto, Ana", 1) + student("b2", "Paz, Luis", 3, type: "eliminado"))
        XCTAssertTrue(page.blocks.first == .tally)
        let (ana, luis) = pair(page.entries)
        XCTAssertEqual(Person("Soto, Ana", avatar: "https://www.u-cursos.cl/f/a1.jpg", url: "\(course)asistencias2/historial?username=a1"), ana.person)
        XCTAssertEqual("1-9", ana.detail)
        XCTAssertFalse(ana.isGone)
        XCTAssertTrue(luis.isGone)
        XCTAssertEqual([Tone.none, Tone.ok, Tone.warn, Tone.wrong, Tone.info], page.roster!.states.map { $0.tone })

        var state = RosterState(page.roster!)
        XCTAssertFalse(state.isChanged)
        state[luis.state!] = "4"
        state[luis.comment!] = "Certificado\nmédico"
        state[luis.isCommentVisible!] = luis.isCommentVisible!.value
        XCTAssertEqual(1, state.count(page.entries))
        XCTAssertEqual([0, 1, 0, 0, 1], state.tally(page.entries).map { $0.count })
        XCTAssertEqual(
            ["csrf=c1", "accion=guardar", "asistencias[a1]=1", "comentario[a1][texto]=",
                "asistencias[b2]=4", "comentario[b2][texto]=Certificado\r\nmédico", "comentario[b2][estado][1]=1"],
            state.encode().plain
        )
        let change = try XCTUnwrap(state.change(.choice(luis.state!)))
        XCTAssertEqual(["Inasistencia", "Falta Justificada"], [change.before, change.now])
        XCTAssertNil(state.change(.text(luis.comment!)))
        // Back to how it was: nothing to save.
        state[luis.state!] = "3"
        state[luis.comment!] = ""
        state[luis.isCommentVisible!] = ""
        XCTAssertFalse(state.isChanged)
    }

    func testSavingKeepsWhatOthersSavedMeanwhile() throws {
        let page = attendance(student("a1", "Soto, Ana", 0) + student("b2", "Paz, Luis", 0))
        var state = RosterState(page.roster!)
        state[page.entries[0].state!] = "1"
        // By now someone else marked Luis.
        let merged = state.onto(attendance(student("a1", "Soto, Ana", 0) + student("b2", "Paz, Luis", 2), csrf: "c2").roster!)!
        XCTAssertEqual(["c2", "1", "2"], merged.encode().filter { $0.name == "csrf" || $0.name.hasPrefix("asistencias") }.map { $0.value })
        XCTAssertTrue(state.missing(in: attendance(student("a1", "Soto, Ana", 1)).roster!).isEmpty)
        XCTAssertEqual(1, state.missing(in: attendance(student("a1", "Soto, Ana", 0)).roster!).count)
        // Ana is no longer there to be marked.
        XCTAssertNil(state.onto(attendance(student("b2", "Paz, Luis", 2)).roster!))
    }

    func testRosterWithAnUnknownInputIsLeftToTheSite() throws {
        let page = attendance(student("a1", "Soto, Ana", 1, extra: #"<input type="text" name="minutos[a1]" />"#))
        XCTAssertNil(page.roster)
        XCTAssertFalse(page.blocks.single.form!.isComplete)
    }

    private static let script =
        "<script>var decimales = 1; nota  = nota.substring( 0, 1 ) + '.' + nota.substring( 1, decimales + 1 ); nota  = 1 <= valor && valor <= 7 ? nota : '';</script>"

    private func grades(_ rows: String, _ heads: String, script: String = script, foot: String = "") -> SitePage { page(
        #"""
\#(script)<ul class="upload"><li><a class="toggleable importar" href="#importar">Subir</a></li></ul>
           <form id="importar" class="importar toggleable" method="post"><input type="file" name="f" /></form>
           <form method="post" id="formulario"><input type="hidden" name="csrf" value="c1" /><div class="filtros"><input type="checkbox" name="obs" value="1" /></div>
           <table id="notas"><thead><tr><th>Nº</th><th><h1>Persona</h1></th>\#(heads)</tr></thead><tbody>\#(rows)</tbody><tfoot>\#(foot)</tfoot></table></form>
"""#,
        "notas/notas?id_evaluacion=1", "notas"
    ) }

    private func who(_ name: String, _ note: String = "") -> String { #"""
<td>1</td><td><div class="objetoflex"><img alt="X" class="foto" src="/f.jpg" /><div>
        <h1><a href="historial?rut=1">\#(name)</a> <a class="badge observacion" href="javascript:x()"></a></h1><h2><span class="noprint">1-9</span><span class="only-print">1-9</span></h2></div></div>
        \#(note.isEmpty ? "" : #"<div class="noprint obs" style="display: none"><span class="ta">\#(note)</span></div>"#)</td>
"""# }

    private func grade(_ rut: Int, _ question: Int, _ value: String) -> String { #"<td><input type="text" name="notas[\#(rut)][\#(question)]" value="\#(value)" /></td>"# }

    func testOnlyChangedGradesAreSent() throws {
        let page = grades(
            "<tr>\(who("Soto, Ana", "Muy bien"))\(grade(1, 1, "2.0"))\(grade(1, 2, "1.0"))<td><span class=\"wrong\">3.0</span></td></tr>" +
                "<tr>\(who("Paz, Luis"))\(grade(2, 1, ""))\(grade(2, 2, ""))<td></td></tr>",
            "<th>P1</th><th>P2</th><th class=\"strong\">Prom.</th>",
            foot: "<tr><td></td><td>Promedio</td><td>2.0</td><td>1.0</td><td>3.0</td></tr>"
        )
        let (ana, luis) = pair(page.entries)
        XCTAssertEqual(["P1", "P2"], ana.grades.map { $0.label })
        XCTAssertEqual(Cell("Prom.", "3.0", Tone.wrong), ana.total)
        XCTAssertEqual("1-9", ana.detail)
        XCTAssertTrue(ana.note.contains("Muy bien"))
        XCTAssertNil(luis.total)
        XCTAssertEqual(Item(title: "Promedio", value: Cell("Prom.", "3.0"), cells: [Cell("P1", "2.0"), Cell("P2", "1.0")]), page.blocks.last!.item)

        var state = RosterState(page.roster!)
        state[ana.grades[1]] = "4.0"
        state[luis.grades[0]] = "9"
        XCTAssertEqual([.text(luis.grades[0])], state.invalid())
        state[luis.grades[0]] = ""
        XCTAssertTrue(state.invalid().isEmpty)
        XCTAssertEqual(["csrf=c1", "notas[1][2]=4.0"], state.encode().plain)
        XCTAssertEqual("1.0", state.change(.text(ana.grades[1]))?.before)
        XCTAssertEqual("4.0", state.change(.text(ana.grades[1]))?.now)
    }

    func testGradesAreWrittenAsTheSiteDoes() throws {
        let scale = GradeScale.of(Self.script)!
        XCTAssertEqual(["5.5", "5.5", "5.0", "6.4", "1.0", "", nil, nil, nil], ["55", "5,5", "5", "6.45", "10", " ", "0.9", "8", "."].map(scale.normalize))
        XCTAssertEqual("5.55", GradeScale(min: 1, max: 7, decimals: 2).normalize("555"))
        // Another rule: not to be guessed.
        XCTAssertNil(GradeScale.of("nota = parseInt( nota );"))
        XCTAssertNil(grades("<tr>\(who("Soto, Ana"))\(grade(1, 1, "2.0"))</tr>", "<th>Nota</th>", script: "").roster)
    }

    func testCalculatedGradesAreOnlyShown() throws {
        let page = grades("<tr>\(who("Soto, Ana", "prom(1,5)"))<td><span>3.4</span></td></tr>", "<th class=\"strong\">Prom.</th>", script: "")
        XCTAssertNil(page.roster)
        XCTAssertEqual("3.4", page.entries.single.total?.text)
    }

    func testEvaluationsAreUnderTheirCategory() throws {
        func row(_ category: String, _ title: String, _ status: String) -> String { #"""
<tr><td>1</td><td>\#(category)</td><td><h1><a href="notas?id_evaluacion=1">\#(title)</a></h1></td>
            <td><a href="javascript:sendStatus('publicar?id_evaluacion=1')" class="status_\#(status)"><span>x</span></a></td></tr>
"""# }
        let page = self.page(
            #"""
<a href="#importar" class="toggleable importar">Importar</a><form id="importar" class="importar toggleable" method="post"><input type="file" name="archivo" /></form>
               <a href="papelera" class="papelera">Papelera (3)</a>
               <table><thead><tr><th>Nº</th><th class="group">Categoría</th><th>Evaluación</th><th>Publicada</th></tr></thead>
               <tbody>\#(row("Controles", "Control 1", "on"))\#(row("Controles", "Control 2", "off"))\#(row("Tareas", "Tarea 1", "on"))</tbody></table>
"""#, "notas/", "notas"
        )
        XCTAssertEqual(["Controles", "Tareas"], page.blocks.compactMap(\.heading))
        let items = page.blocks.compactMap(\.item)
        XCTAssertEqual([[], [Pill("No publicada", Tone.warn)], []], items.map { $0.pills })
        XCTAssertTrue(items.allSatisfy { $0.cells.isEmpty })
        XCTAssertEqual(["Papelera (3)"], page.actions.map { $0.label })
    }

    private func act(_ box: String) -> SitePage { page(
        #"""
<div class="caja"><h2>Consideraciones</h2><ol><li>Una sola vez</li></ol></div><form class="filtros"><label><input type="checkbox" name="mostrar" />Mostrar</label></form>
           <form method="post" id="formulario"><input type="hidden" name="accion" value="enviar" /><table id="acta"><thead><tr><th>Nº</th><th class="responsive-main">Persona</th><th></th><th>Nota</th><th>Fecha</th></tr></thead>
           <tbody><tr><td>1</td><td><img alt="X" class="foto" src="/f.jpg" /><h1>Soto, Ana</h1><div class="formula dialog"><span>4.7</span></div></td><td>\#(box)</td><td><h1 class="strong">4.7</h1></td>
           <td class="ok"><h1>22/12</h1><h2>Por <a class="usuario" href="/usuario/a/">Eva</a></h2></td></tr></tbody></table></form>
"""#, "actas/", "actas"
    ) }

    func testSentFinalGradesAreShownAndTheRestLeftToTheSite() throws {
        let (rules, sent) = pair(act("").blocks)
        XCTAssertEqual([Block.text(html: "• Una sola vez")], rules.fold!.rows)
        let ana = sent.item!
        XCTAssertEqual("Soto, Ana", ana.person?.name)
        XCTAssertEqual("4.7", ana.value?.text)
        XCTAssertEqual([Cell("Fecha", "22/12 · Por Eva", Tone.ok)], ana.cells)
        XCTAssertTrue(act(#"<input type="checkbox" name="enviar[1]" />"#).blocks.contains { $0.form != nil })
    }

    func testSubmissions() throws {
        let page = self.page(
            #"""
<form method="post" id="form"><input type="hidden" name="accion" value="bajar" /><table id="lista_entregas"><thead><tr><th><input type="checkbox" name="td" /></th><th>Persona</th><th>Entrega</th><th>Tiempo Dedicado</th></tr></thead>
               <tbody><tr><td><input type="checkbox" name="seleccion[]" value="7" /></td><td><img alt="X" class="foto" src="/f.jpg" /><h1><a href="feedback?id=1&id_entrega=7">Soto, Ana</a></h1><h2>1-9</h2></td>
               <td><h1><a class="file txt" href="corregir?_bajar=1&bajar=7">Entrega del 14/11</a> <em>2 kb</em> <div class="pill wrong">Atraso</div></h1></td><td class="ok"><h1>50m</h1></td></tr>
               <tr><td></td><td><h1>Paz, Luis</h1><h2>1-9</h2></td><td></td><td></td></tr></tbody></table></form>
"""#, "tareas/corregir?id=1", "tareas"
        )
        let all = page.actions.single
        XCTAssertTrue(all.isDownload)
        XCTAssertEqual(["accion=bajar", "seleccion[]=7"], all.post?.plain)
        let (ana, luis) = pair(page.blocks.map { $0.item! })
        XCTAssertEqual("\(course)tareas/corregir?_bajar=1&bajar=7", ana.download)
        XCTAssertEqual("\(course)tareas/feedback?id=1&id_entrega=7", ana.url)
        XCTAssertEqual("Entrega del 14/11", ana.date)
        XCTAssertEqual([Pill("Atraso", Tone.wrong)], ana.pills)
        XCTAssertEqual([Cell("Tiempo Dedicado", "50m", Tone.ok)], ana.cells)
        XCTAssertNil(luis.download)
    }

    func testWhatAClassIsLike() throws {
        let dot = #"<span title="Mujer" class="viz-dots-element"><strong>1</strong></span>"#
        let bars = page(#"<div class="stats"><h1>Sexo</h1><div class="viz viz-dots">\#(dot)\#(dot)<span title="Hombre" class="viz-dots-element"></span></div></div>"#, "integrantes/stats", "integrantes").blocks
        XCTAssertEqual([Block.heading("Sexo"), Block.bar(Bar(label: "Mujer", value: "2", percent: 100, tone: .none)), Block.bar(Bar(label: "Hombre", value: "1", percent: 50, tone: .none))], bars)
    }

    func testTeachersRoutes() throws {
        XCTAssertTrue(SiteRoutes.isNative("\(course)servicios/"))
        XCTAssertTrue(SiteRoutes.isNative("\(course)servicios/visibilidades"))
        XCTAssertFalse(SiteRoutes.isNative("\(course)servicios/importar"))
        XCTAssertTrue(SiteRoutes.isNative("\(course)integrantes/stats"))
        XCTAssertFalse(SiteRoutes.isNative("\(course)integrantes/agregar"))
    }
}

extension SitePage {
    fileprivate var entries: [Entry] { blocks.compactMap(\.entry) }
}
