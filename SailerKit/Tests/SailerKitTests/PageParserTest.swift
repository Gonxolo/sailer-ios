import XCTest
@testable import SailerKit

/// The markup is the site's; the people, courses and texts are made up.
final class PageParserTest: XCTestCase {

    private let course = "https://www.u-cursos.cl/ingenieria/2026/1/XX1001/1/"

    private func page(_ body: String, _ path: String = "foro/", _ module: String = "foro", around: String = "") -> SitePage {
        try! PageParser.parse(
        #"""
<html><head><title>XX1001-1 Curso :: Foro</title></head><body class="logeado"><div id="navigation-wrapper">\#(around)
           <div id="body" class="ucursos \#(module) focus-dark">\#(body)</div></div></body></html>
"""#, course + path)
    }

    private func time(_ short: String, _ long: String) -> String {
        #"<span class="tiempo_rel" data-time="1"><span class="no-excel only-movil">\#(short)</span><span class="no-excel no-movil">\#(long)</span><span class="only-excel">2026-01-01 10:00:00</span></span>"#
    }

    private func share(_ label: String, _ amount: Int, _ tone: Tone) -> Share { Share(label: label, amount: Double(amount), text: "\(amount)", tone: tone) }

    func testLoggedOutPageIsRejected() throws {
        XCTAssertThrowsError(try PageParser.parse("<body class='deslogeado'></body>", course)) { XCTAssertTrue($0 is PageParser.LoggedOut) }
    }

    func testPlaceTabsActionsAndNextPage() throws {
        let p = page(
            #"""
<ul class="modulo"><li class="sel"><a href=".">Todos</a></li><li><a href="mis_mensajes">Mis Mensajes</a></li></ul>
               <a class="boton primary" href="mensaje?id_tema=">Agregar</a> <a class="boton" href="javascript:x()">No</a>
               <a class="boton confirm borrar" href="evento?accion=borrar&id=">Borrar</a>
               <ul class="paginas"><li class="siguiente"><a href="?offset=1">»</a></li></ul>
"""#,
            around: #"""
<div class="curso"><h1>Curso <a class="menu_curso">x</a><ul id="menu_curso"><li><a href="?fav=1">Favorito</a></li></ul></h1><h2>XX1001-1</h2></div>
               <ul class="modulos"><li class="sel"><a href="\#(course)foro/"><img src="https://static.u-cursos.cl/images/servicios/foro_v1.svg"><span>Foro</span></a></li>
               <li><a href="\#(course)integrantes/">Integrantes</a></li></ul>
"""#
        )
        XCTAssertEqual("foro", p.module)
        XCTAssertEqual("Curso", p.place.title)
        XCTAssertEqual(["Favorito"], p.place.actions.map { $0.label })
        XCTAssertEqual(["Todos", "Mis Mensajes"], p.tabs.map { $0.label })
        XCTAssertEqual([Link("Agregar", "\(course)foro/mensaje?id_tema=")], p.actions)
        XCTAssertEqual("\(course)foro/?offset=1", p.next)

        let sections = SitePlace.withHistory(p.place.sections, "Historial")
        XCTAssertEqual(["Foro", "Historial", "Integrantes"], sections.map { $0.label })
        XCTAssertEqual("\(course)historial/", sections[1].url)
        XCTAssertEqual("https://static.u-cursos.cl/images/servicios/historial_v1.svg", sections[1].icon)
        XCTAssertEqual(sections, SitePlace.withHistory(sections, "Historial"))
    }

    func testGradesInTheHistoryLeadToTheirRow() throws {
        func row(_ service: String, _ title: String) -> String { #"""
<li class="objetoflex"><div class="cargo"><img src="https://static.u-cursos.cl/images/servicios/\#(service)_v1.svg" class="icono"></div>
            <div><h1>\#(title) <em>\#(time("9 Dic", "9 de Diciembre"))</em></h1><h2><a class="usuario" href="/usuario/a/">Ana</a></h2></div></li>
"""# }
        let rows = page("<ul>\(row("notas", "C1+C2 (50%)"))\(row("notas", "Nota Final"))\(row("foro", "Hola"))</ul>", "historial/", "historial").blocks.map { $0.item! }
        XCTAssertNil(rows[2].url)
        XCTAssertTrue(SiteRoutes.isNative(rows[0].url!))
        XCTAssertTrue(rows[0].url!.hasPrefix("\(course)notas/#"))

        func grade(_ id: Int, _ title: String) -> String { #"<tr><td><h1>\#(title) <a class="opcion stats" href="?id_evaluacion=\#(id)&escala=0"><span class="tooltip">Estadísticas</span></a></h1></td><td><h1 class="strong">5.0</h1></td></tr>"# }
        let head = "<table><thead><tr><th>Evaluación</th><th>Prom.</th></tr></thead><tbody>"
        let grades = page("\(head)\(grade(1, "C1+C2 (50%)"))\(grade(2, "Nota final"))\(grade(3, "Nota Final"))</tbody></table>", "notas/alumno", "notas")
        XCTAssertEqual("\(course)notas/alumno?id_evaluacion=1&escala=0", Grades.find(rows[0].url!, in: grades)?.url)
        XCTAssertEqual("\(course)notas/alumno?id_evaluacion=3&escala=0", Grades.find(rows[1].url!, in: grades)?.url)
        XCTAssertNil(Grades.find(rows[1].url!, in: page("\(head)\(grade(1, "Examen"))</tbody></table>", "notas/alumno", "notas")))
        XCTAssertNil(Grades.find("\(course)notas/", in: grades))
    }

    func testMaterialRow() throws {
        let p = page(
            #"""
<form action="bajar" id="form"><table><thead><tr><th class="nodownload"><input type="checkbox"></th><th>Nº</th><th class="responsive-main">Título</th><th>Por</th></tr></thead>
               <tbody><tr class="separador"><td></td><td colspan="3">Guías</td></tr><tr class="nuevo"><td><input type="checkbox"></td><td>1</td>
               <td><h1><a href="detalle?id=7"><img class="icono" src="/d/pdf.svg"> Guía 1.pdf</a>
               <a class="star on" href="javascript:quickAjax( '?accion=star&id=7',function(){});">s</a> <a class="download hover" href="bajar?id=7">D</a></h1><h2>1.4 mb</h2></td>
               <td><div class="objetoflex"><img class="avatar" alt="Ana P." src="/a.svg"><h1><a class="usuario" href="/usuario/1/">Ana Pérez</a></h1><h2>\#(time("2 Sep", "2 de Septiembre"))</h2></div></td></tr></tbody></table></form>
"""#,
            "material_docente/", "material_docente"
        )
        XCTAssertEqual(Block.heading("Guías"), p.blocks[0])
        let item = p.blocks[1].item!
        XCTAssertEqual("Guía 1.pdf", item.title)
        XCTAssertEqual("1.4 mb", item.subtitle)
        XCTAssertEqual("\(course)material_docente/detalle?id=7", item.url)
        XCTAssertEqual("\(course)material_docente/bajar?id=7", item.download)
        XCTAssertEqual("Ana Pérez", item.person?.name)
        XCTAssertEqual("2 Sep", item.date)
        XCTAssertEqual(Star(isOn: true, url: "\(course)material_docente/?accion=star&id=7"), item.star)
        XCTAssertTrue(item.isUnread)
    }

    func testGradeRow() throws {
        let p = page(
            #"""
<table><thead><tr><th>Evaluación</th><th>P1</th><th>P2</th><th>Prom.</th></tr></thead><tbody><tr>
               <td><h1>Control 1</h1><h2>\#(time("9 Sep", "9 de Septiembre"))</h2></td><td><h1><span class="wrong">3.0</span></h1><h2>1/2</h2></td>
               <td><h1><span class=""></span></h1></td><td><h1 class="strong"><span class="">5.5</span></h1></td></tr></tbody></table>
"""#, "notas/alumno", "notas"
        )
        let item = p.blocks.single.item!
        XCTAssertEqual("Control 1", item.title)
        XCTAssertEqual("9 Sep", item.subtitle)
        XCTAssertEqual(Cell("Prom.", "5.5"), item.value)
        XCTAssertEqual([Cell("P1", "3.0 · 1/2", Tone.wrong)], item.cells)
    }

    func testDetailsKeepTheHour() throws {
        let p = page(#"<table class="detalle"><tbody><tr><th>Hasta</th><td>\#(time("25 Nov", "25 de Noviembre a las 23:59 hrs."))</td></tr></tbody></table>"#, "tareas/detalle", "tareas")
        let field = p.blocks.single.field!
        XCTAssertTrue(field.html.contains("23:59"), field.html)
        XCTAssertFalse(field.html.contains("25 Nov<"))
    }

    private var thread: String { #"""
<div id="raiz_10" class="new"><div class="sticky"><div class="cargo cargo-profesor_auxiliar"><img class="avatar" alt="A" src="/a.svg"></div><h1><a id="mensaje-titulo" href="javascript:t()">Hola</a><em>2</em></h1>
        <h2><a class="usuario" href="/usuario/1/">Ana</a> <em>\#(time("1 Dic", "1 de Diciembre"))</em></h2></div>
        <div id="mensaje_10" class="msg raiz"><div class="texto"><span class="ta">Texto <b>uno</b></span><ul class="opciones"><li><a href="javascript:responder( 10 )">R</a></li><li><a class="permalink" href="\#(course)foro/o/10">P</a></li></ul></div>
        <div id="mensaje_11" class="msg hijo"><span class="autor"><img class="cargo" title="Estudiante" src="https://static.u-cursos.cl/images/cargos/alumno.svg"> <a class="usuario" href="/usuario/2/">Beto</a></span><div class="texto"><span class="ta">Dos</span><ul class="menu"><li><a href="#mensaje_10">Padre</a></li></ul></div></div>
        <div id="mensaje_12" class="msg hijo"><span class="autor"><a class="usuario" href="/usuario/1/">Ana</a></span><div class="texto"><span class="ta">Tres</span><ul class="menu"><li><a href="#mensaje_11">Padre</a></li></ul></div></div></div></div>
"""# }

    func testForumListsConversations() throws {
        let item = page(thread).blocks.single.item!
        XCTAssertEqual("Hola", item.title)
        XCTAssertEqual("\(course)foro/o/10", item.url)
        XCTAssertEqual("Texto uno", item.subtitle)
        XCTAssertTrue(item.isUnread)
    }

    func testForumConversationIsATree() throws {
        let posts = page(thread, "foro/?offset=0&id_mensaje=11").blocks.map { $0.post! }
        XCTAssertEqual([0, 1, 2], posts.map { $0.depth })
        XCTAssertEqual(["Ana", "Beto", "Ana"], posts.map { $0.person?.name })
        XCTAssertEqual(["", "", "Beto"], posts.map { $0.answers })
        XCTAssertEqual([false, false, true], posts.map { $0.isByStarter })
        XCTAssertTrue(posts[0].canReply)
        XCTAssertTrue(page(thread, "foro/?offset=0&id_mensaje=99").blocks.isEmpty)
    }

    func testOpenConversationComesAlone() throws {
        let around = #"<ul class="modulo"><li class="sel"><a href="\#(course)foro/">Todos</a></li><li><a href="\#(course)foro/mis">Mis</a></li></ul><a class="boton" href="\#(course)foro/mensaje?id_tema=">Agregar</a>"#
        let pages = #"<ul class="paginas"><li class="siguiente"><a href="\#(course)foro/?offset=1">Siguiente</a></li></ul>"#
        let other = thread.replacingOccurrences(of: "raiz_10", with: "raiz_20").replacingOccurrences(of: "mensaje_1", with: "mensaje_2")
        let open = page(around + other + thread + pages, "foro/?offset=0&id_mensaje=11")
        XCTAssertEqual(["10", "11", "12"], open.blocks.map { $0.post!.id })
        XCTAssertNil(open.next)
        XCTAssertTrue(open.tabs.isEmpty && open.actions.isEmpty)
        let list = page(around + other + thread + pages)
        XCTAssertEqual("\(course)foro/?offset=1", list.next)
        XCTAssertEqual(2, list.blocks.count)
    }

    func testThreadLinesGoOnWhileThereAreRepliesToCome() throws {
        // 0 root; 1 a; 2 a1; 3 a1x; 2 a2; 1 b
        let depths = [0, 1, 2, 3, 2, 1]
        XCTAssertEqual([[], [1], [1, 2], [1, 2], [1], []], Conversation.openLevels(depths).map { $0.subtracting([0]) })
        XCTAssertEqual([5, 3, 1, 0, 0, 0], depths.indices.map { Conversation.replies(depths, $0) })
    }

    func testForumShowsWhatPeopleAreInTheCourse() throws {
        let icons = "https://static.u-cursos.cl/images/cargos"
        let auxiliar = Role(name: "Profesor auxiliar", icon: "\(icons)/profesor_auxiliar.svg")
        XCTAssertEqual(auxiliar, page(thread).blocks.single.item!.person?.role)
        let posts = page(thread, "foro/?offset=0&id_mensaje=11").blocks.map { $0.post! }
        XCTAssertEqual([auxiliar, Role(name: "Estudiante", icon: "\(icons)/alumno.svg"), nil], posts.map { $0.person?.role })
    }

    func testFormulasKeepTheirAddress() throws {
        let html = PageParser.richHTML(readHTML(
            #"<p><img class="latex" src="?_textarea=latex&amp;md5=ab.svg" alt="x^2" data-src="JTVD"> <img src="/blank.gif" data-src="/r/foto.jpg"></p>"#, "\(course)foro/").body()!)
        let images = readHTML(html).all("img").map { $0["src"] }
        XCTAssertEqual(["\(course)foro/?_textarea=latex&md5=ab.svg", "https://www.u-cursos.cl/r/foto.jpg"], images)
        XCTAssertEqual([true, false], images.map(Formula.isFormula))
    }

    func testFormulasTakeTheTextColor() throws {
        let svg = "<svg width='1pt'><g fill='#fff'/><rect fill='#000000' stroke=\"#FFF\"/><g fill='#ff0000'/><g fill='#fff000'/></svg>"
        XCTAssertEqual("<svg fill='#123456' width='1pt'><g fill='#123456'/><rect fill='#123456' stroke='#123456'/><g fill='#ff0000'/><g fill='#fff000'/></svg>", Formula.recolor(svg, "#123456"))
    }

    func testInitialsAreNotAPhoto() throws {
        let photo = "https://static.u-cursos.cl/r/usuario/1/datos_usuario/av_1.jpg"
        XCTAssertEqual(photo, Person("Ana", avatar: photo).photo)
        XCTAssertNil(Person("Ana", avatar: "https://static.u-cursos.cl/images/siglas/A.svg").photo)
        XCTAssertNil(Person("Ana").photo)
    }

    func testOfficialPhotosHaveALargerVersion() throws {
        func large(_ avatar: String) -> String? { Person("Ana", avatar: avatar).largePhoto }
        XCTAssertEqual("https://ucampus.uchile.cl/d/r/usuario/1/perfil/ab_200.jpg", large("https://ucampus.uchile.cl/d/r/usuario/1/perfil/ab.jpg"))
        XCTAssertNil(large("https://ucampus.uchile.cl/d/r/usuario/1/perfil/ab_200.jpg"))
        XCTAssertNil(large("https://static.u-cursos.cl/r/usuario/1/datos_usuario/av_1.jpg"))
    }

    func testProfileFormKeepsItsExplanations() throws {
        let html = #"""
<form method="post" action="?"><table><tbody>
            <tr class="separador"><td>Información Privada <em>sólo visible por profesores</em></td></tr>
            <tr><th>Foto Oficial</th><td id="foto"><img class="photo foto" src="/f.jpg"><p>Cámbiala</p></td></tr>
            <tr><th>Datos</th><td><a class="boton" href="https://a.cl/">Uno</a> <a class="boton" href="https://b.cl/">Dos</a></td></tr>
            <tr><th>Avatar</th><td><div id="avatar"><img class="avatar" src="/a.jpg"></div><span class="ayuda">Sin ofender.</span><ul>
            <li><label><input type="radio" name="tipo" value="ninguno" onclick="$('#avatar').html( '&lt;img src=\'https://www.u-cursos.cl/DR.svg\' /&gt;' )">Ninguno</label></li>
            <li><label><input type="radio" name="tipo" value="foto" onclick="$('#avatar').html( $('#foto').html() )" checked>Usar mi foto</label></li>
            <li><label><input type="radio" name="tipo" value="otro">Personalizado...</label><div style="display: none"><input type="hidden" name="avatar[]" class="_upload"></div></li></ul></td></tr>
            <tr><th>Orden</th><td><label><h1><input type="radio" name="listas" value="a" checked> Apellidos</h1><h2>Social</h2></label></td></tr>
            </tbody></table><input type="submit" value="Guardar"></form>
"""#
        let form = page(html, "datos_usuario/editar", "datos_usuario").blocks.single.form!
        XCTAssertEqual(SiteForm.Field.section(SiteForm.Section(label: "Información Privada", note: "Sólo visible por profesores")), form.fields[0])
        XCTAssertEqual("https://www.u-cursos.cl/f.jpg", form.fields[1].asInfo!.image)
        XCTAssertEqual([Link("Uno", "https://a.cl/"), Link("Dos", "https://b.cl/")], form.fields[2].asInfo!.links)
        let avatar = form.fields[3].asChoice!
        XCTAssertEqual("Sin ofender.", avatar.note)
        XCTAssertEqual(["https://www.u-cursos.cl/DR.svg", "https://www.u-cursos.cl/f.jpg", nil], avatar.options.map { $0.image })
        let file = form.fields[4].asFile!
        var state = FormState(form)
        XCTAssertFalse(state.isShown(file))
        XCTAssertEqual(["avatar[]="], state.encode(form.submits.single, files: [file: ["x"]]).filter { $0.name.contains("avatar") }.plain)
        state[avatar] = "otro"
        XCTAssertTrue(state.isShown(file))
        XCTAssertEqual(SiteForm.Option(value: "a", label: "Apellidos", detail: "Social"), form.fields[5].asChoice!.options.single)
    }

    func testCourseFieldsTellTheSemester() throws {
        func from(_ path: String) -> String { page(#"""
<table class="detalle"><tbody><tr><th>Enviado desde</th><td>
            <h1><a href="https://www.u-cursos.cl/\#(path)">Nombre</a></h1><h2>XX1001-1</h2></td></tr></tbody></table>
"""#, "correo/o/1", "correo")
            .blocks.single.field!.html }
        XCTAssertTrue(from("ingenieria/2026/1/XX1001/1/").contains("XX1001-1 · Otoño 2026"))
        XCTAssertTrue(from("ingenieria/2025/2/XX1001/1/").contains("XX1001-1 · Primavera 2025"))
        XCTAssertTrue(from("ingenieria/2026/3/XX1001/1/").contains("XX1001-1 · Verano 2026"))
        XCTAssertFalse(from("uchile/2022/0/COMXX/1/").contains("·"))
    }

    func testFieldsListPeople() throws {
        let icon = "https://static.u-cursos.cl/images/cargos/alumno.svg"
        let field = page(#"""
<table class="detalle"><tbody><tr><th>Participantes</th><td id="destinatarios"><ul>
            <li class="objetoflex"><div class="cargo cargo-alumno"><img alt="Ana" class="logo avatar chica" src="/a.jpg"></div><div><h1>Ana </h1></div></li>
            <li><a href="javascript:$('#destinatarios').html( quickAjax( '?id=1&amp;accion=destinatarios' ) );void(0);">y 82 más...</a></li><li></li></ul></td></tr></tbody></table>
"""#,
            "correo/detalle?id=1", "correo").blocks.single.field!
        XCTAssertEqual("", field.html)
        XCTAssertEqual([Person("Ana", avatar: "https://www.u-cursos.cl/a.jpg", role: Role(name: "Alumno", icon: icon))], field.people)
        XCTAssertEqual(Link("y 82 más...", "\(course)correo/detalle?id=1&accion=destinatarios"), field.more)

        let all = PageParser.people(#"""
<ul class="list-unstyled multi"><li><h1><img alt="Ana" class="logo avatar chica" src="/a.jpg" /> Ana </h1><h2><img src="\#(icon)" title="Estudiante" class="cargo" /> </h2></li>
            <li><h1><img alt="Beto" class="logo avatar chica" src="/b.jpg" /> Beto </h1><h2></h2></li></ul>
"""#, field.more!.url)
        XCTAssertEqual([Person("Ana", avatar: "https://www.u-cursos.cl/a.jpg", role: Role(name: "Estudiante", icon: icon)), Person("Beto", avatar: "https://www.u-cursos.cl/b.jpg")], all)
    }

    func testMailsTellWhoReadThem() throws {
        let mail = #"""
<div class="msg" id="7"><div class="autor"><h1>Ana</h1></div><div class="texto"><span class="ta">Hola</span></div>
            <div class="lect"><a class="lecturas" href="javascript:lecturas( 7 );void(0)">74</a><div class="lista" id="l7"></div></div></div>
"""#
        let script = #"""
<script>function lecturas( id ) { o.html( '' );
            quickAjax( '\#(course)correo/detalle?accion=lecturas&id=1&id_mensaje='+id, function( txt ) { o.html( txt ); } ); }</script>
"""#
        func pill(_ body: String) -> Pill { page(body, "correo/detalle?id=1", "correo").blocks.single.post!.pills.single }
        XCTAssertEqual(Pill("👁 74", people: "\(course)correo/detalle?accion=lecturas&id=1&id_mensaje=7"), pill(mail + script))
        XCTAssertEqual(Pill("👁 74"), pill(mail))
    }

    func testAttendanceIsAChart() throws {
        let p = page(#"""
<table class="form"><tbody>
            <tr><th class="">Sin Información</th><td><span class=""><h1>0</h1></span></td><td width="50%" rowspan="3"><div class="viz viz-google chart"></div><script>templatelib.chart()</script></td></tr>
            <tr><th class="ok">Asistida</th><td><span class="ok"><h1>6</h1><h2>75%</h2></span></td></tr>
            <tr><th class="wrong">Inasistencia</th><td><span class="wrong"><h1>2</h1><h2>25%</h2></span></td></tr>
            <tr><th>Total Clases</th><td colspan="2">8</td></tr>
            <tr class="foot"><th>Asistencia</th><td colspan="2"><h1>75%</h1><h2>( Asistidas ) / ( Todas )</h2></td></tr></tbody></table>
            <h1>Detalle <em>8</em></h1><table><thead><tr><th class="number">Nº</th><th class="tipo group">Tipo</th><th class="string">Título</th><th class="number">Estado</th></tr></thead>
            <tbody><tr><td>1</td><td></td><td><h1>Lab</h1><h2>11 Nov</h2></td><td class="wrong"><h1>Inasistencia</h1></td></tr></tbody></table>
"""#, "asistencias2/historial", "asistencias2")
        XCTAssertEqual(Shares(
            label: "Asistencia", value: "75%",
            shares: [share("Sin Información", 0, Tone.none), share("Asistida", 6, Tone.ok), share("Inasistencia", 2, Tone.wrong)],
            totals: [Cell("Total Clases", "8")], notes: ["(Asistidas) / (Todas)"]
        ), p.blocks[0].shares)
        XCTAssertEqual(Block.heading("Detalle (8)"), p.blocks[1])
        let item = p.blocks[2].item!
        XCTAssertEqual(["Lab", "11 Nov"], [item.title, item.subtitle])
        XCTAssertEqual(Cell("Estado", "Inasistencia", Tone.wrong), item.value)
    }

    func testCommentsAreMessages() throws {
        func blocks(_ comments: String) -> [Block] { page(#"""
<table class="form"><tbody><tr><th>Última Modificación</th><td>\#(time("2 Dic 2022", "02/12/22 a las 20:21 hrs."))</td></tr>
            <tr><th>Comentarios</th><td><script>coms.init( '1' );</script><ul id="comentarios"><li id="com"><textarea id="comentario"></textarea><iframe name="if"></iframe></li>
            \#(comments)</ul></td></tr></tbody></table>
"""#, "mi_blog/detalle?id=1", "mi_blog").blocks }
        let shown = blocks(#"""
<li id="com7"><h1><img alt="Ana" class="logo avatar chica" src="/a.jpg"> <a class="usuario" href="/usuario/1/">Ana</a></h1>
            <h2>\#(time("3 Jul 2021", "03/07/21 a las 00:12 hrs."))</h2><p class="texto"><span class="ta">Yo <b>sí</b> :D</span></p></li>
"""#)
        XCTAssertEqual("02/12/22 a las 20:21 hrs.", RichText(shown[0].field!.html).plainText)
        XCTAssertEqual(Block.heading("Comentarios (1)"), shown[1])
        XCTAssertEqual(Post(id: "com7", person: Person("Ana", avatar: "https://www.u-cursos.cl/a.jpg", url: "https://www.u-cursos.cl/usuario/1/"), date: "3 Jul 2021", html: "Yo <b>sí</b> :D"), shown[2].post)
        XCTAssertEqual(3, shown.count)
        XCTAssertEqual(1, blocks("").count)
    }

    func testPdfsHaveAPreview() throws {
        func blocks(_ data: String) -> [Block] { page(#"""
<div class="objeto"><h1>Tarea 1.pdf</h1></div><div class="streaming no-movil"><div>
            <object type="application/pdf" data="\#(data)"></object></div></div>
            <table class="form"><tbody><tr><th>Autor</th><td>Ana</td></tr></tbody></table>
"""#, "material_docente/detalle?id=1", "material_docente").blocks }
        let shown = blocks("bajar?id=1")
        XCTAssertEqual(Block.preview(Preview(url: "\(course)material_docente/bajar?id=1", name: "Tarea 1.pdf")), shown[1])
        XCTAssertEqual("Autor", shown[2].field!.label)
        XCTAssertFalse(blocks("https://otro.cl/a.pdf").contains { if case .preview = $0 { true } else { false } })
    }

    func testCompressedFilesSayWhereTheirContentsAre() throws {
        let zip = page(#"""
<div class="objeto"><h1>a.zip</h1></div><span id="compress" class="espera">Cargando contenidos...</span>
            <script> quickAjax( 'compress?id=1', function( t ) {} ); </script>
"""#, "material_docente/detalle?id=1", "material_docente")
        XCTAssertEqual("\(course)material_docente/compress?id=1", zip.contents)
        XCTAssertFalse(zip.blocks.contains { $0.text != nil })
    }

    func testFrontPageNewsAreCompleted() throws {
        let news = "https://www.u-cursos.cl/ingenieria/2/novedades_institucion/"
        let front = page(#"<h2>Noticias</h2><ul><li><a href="\#(news)o/7">Uno</a></li><li><a href="\#(news)o/8">Dos</a></li></ul>"#, "datos_institucion/", "datos_institucion")
        XCTAssertEqual(news, News.section(front))
        XCTAssertTrue(News.isIncomplete(front.blocks))
        let post = Post(id: "7", title: "Uno", url: "x", person: Person("Ana"), date: "7h", html: "<p>Hola <b>a todos</b></p>", pills: [Pill("Deportes")])
        let blocks = News.complete(front.blocks, from: [.post(post)])
        XCTAssertEqual(Block.heading("Noticias"), blocks[0])
        XCTAssertEqual(Item(title: "Uno", url: "\(news)o/7", subtitle: "Hola a todos", person: post.person, date: "7h", pills: post.pills), blocks[1].item)
        XCTAssertEqual(front.blocks[2], blocks[2])
        XCTAssertNil(News.section(page(#"<ul><li><a href="\#(news)o/7">Uno</a></li></ul>"#)))
    }

    func testPagesAreReadAsWindows1252() throws {
        XCTAssertEqual("Auxiliares – Escuela", "Auxiliares " + SiteEncoding.decode(Data([0x96]), SiteEncoding.charset(of: "text/html; charset=iso-8859-1")) + " Escuela")
        XCTAssertEqual(.utf8, SiteEncoding.charset(of: "application/json; charset=UTF-8"))
        XCTAssertEqual(.utf8, SiteEncoding.charset(of: nil))
    }

    func testEventFormHasDatesAndTimes() throws {
        let p = page(
            #"""
<form method="post"><input type="hidden" name="csrf" value="c"><table class="form"><tbody><tr class="req"><th>Título</th><td><input type="text" name="evento[titulo]" maxlength="80"></td></tr>
               <tr class="req"><th>Intervalo</th><td><span class="calendario"><input type="hidden" name="evento[fecha_ini]" value="0"><input type="text" class="date"></span>
               <span class="hora"><input class="hora" type="text" name="evento[hora_ini]" value="" inputmode="numeric"></span> hasta <span class="calendario"><input type="hidden" name="evento[fecha_fin]" value="1700000000"><input type="text" class="date"></span>
               <div class="no-req"><label><input type="checkbox" name="evento[todo_dia]" value="1" onclick="$('.hora').toggle()">Todo el día</label></div></td></tr>
               <tr><th>Tipo</th><td><select name="evento[tipo]"><option value="">-</option><option value="+">Otro...</option></select><input class="html_select_otro" name="tmp_evento[tipo]" rel="evento[tipo]"></td></tr>
               <tr><th>Descripción</th><td><textarea class="tinymce" name="desc"></textarea></td></tr></tbody></table><input type="submit" value="Guardar"></form>
"""#,
            "calendario/evento", "calendario"
        )
        let form = p.blocks.single.form!
        XCTAssertEqual("\(course)calendario/evento", form.action)
        XCTAssertEqual([SiteForm.Submit(label: "Guardar", value: "Guardar")], form.submits)
        let hidden = form.fields.filter(\.isHidden), shown = form.fields.filter { !$0.isHidden }
        XCTAssertEqual(["csrf"], hidden.map { $0.name })
        XCTAssertEqual(
            ["evento[titulo]", "evento[fecha_ini]", "evento[hora_ini]", "evento[fecha_fin]", "evento[todo_dia]", "evento[tipo]", "desc"], shown.map { $0.name }
        )
        XCTAssertNil(shown[1].asDate!.epochSeconds)
        XCTAssertEqual(1_700_000_000, shown[3].asDate!.epochSeconds)
        XCTAssertEqual("Desde", shown[1].label)
        XCTAssertEqual("Hasta", shown[3].label)
        XCTAssertTrue(shown[4].asCheck!.hidesTimes)
        XCTAssertEqual("tmp_evento[tipo]", shown[5].asChoice!.otherName)
        XCTAssertEqual(.rich, shown[6].asText!.kind)
    }

    func testItemsOwnTabsAndDelete() throws {
        let p = page(#"""
<ul class="modulo"><li><a href="semana">Semana</a></li><li><a href="mes">Mes</a></li></ul>
            <ul class="submodulo"><li><a href="detalle?id=1">Detalle</a></li><li class="sel"><a href="evento?id=1">Editar</a></li></ul>
            <form method="post"><table class="form"><tbody><tr><th>Título</th><td><input type="text" name="t"></td></tr></tbody></table>
            <input type="submit" value="Guardar"><a class="boton confirm borrar" href="evento?accion=borrar&id=1">Borrar</a></form>
"""#, "horario/evento?id=1", "horario")
        XCTAssertEqual(["Detalle", "Editar"], p.tabs.map { $0.label })
        XCTAssertEqual([Link("Borrar", "\(course)horario/evento?accion=borrar&id=1", needsConfirmation: true)], p.actions)
    }

    func testFiltersKeepTheFormsOtherFields() throws {
        let p = page(#"<form class="filtros"><input type="hidden" name="a" value="ñ"><select name="escala" onchange="this.form.submit()"><option value="">Sin</option><option value="4" selected>0% - 100%</option></select></form>"#, "notas/alumno?x=1", "notas")
        let filter = p.blocks.single.filter!
        XCTAssertEqual("\(course)notas/alumno?a=%F1&escala=4", filter[1].url)
        XCTAssertTrue(filter[1].isSelected)
    }

    func testSwitchesOnlyInChannels() throws {
        let table = #"<table><thead><tr><th>Canales</th><th>Push</th></tr></thead><tbody><tr><td><h1>Foro</h1></td><td><a class="status_on" href="javascript:sendStatus('?accion=x', 'i', '')">on</a></td></tr></tbody></table>"#
        XCTAssertEqual(Block.switches("Foro", [Switch(label: "Push", isOn: true, url: "\(course)mis_canales/configurar?accion=x")]), page(table, "mis_canales/configurar", "mis_canales").blocks.single)
        // Elsewhere they publish or hide things for everyone: left to the site.
        XCTAssertFalse(page(table, "votaciones/", "votaciones").blocks.contains(where: \.isSwitches))
    }

    func testTextOutsideTheSitesCharsetIsSentAsEntities() throws {
        XCTAssertEqual("a%F1o+%26%23128512%3B", SiteEncoding.encode("año 😀"))
    }

    func testProfileAndSessions() throws {
        let profile = page(#"<table class="detalle"><tbody><tr><th class="avatar"><img alt="Ana Pérez" src="/a.jpg"></th></tr><tr><th>Cumpleaños</th><td>Hoy</td></tr></tbody></table>"#, "x", "datos_usuario")
        let card = profile.blocks.single.profile!
        XCTAssertEqual("Ana Pérez", card.person.name)
        XCTAssertEqual("Cumpleaños", card.fields.single.label)

        let sessions = page(#"""
<table><thead><tr><th class="responsive-main">Dispositivo</th><th class="opciones"></th></tr></thead><tbody>
            <tr class="separador"><td colspan="2">Activas <em>1</em></td></tr>
            <tr><td><h1>Chrome</h1></td><td><a href="?accion=cerrar&id=5" class="salir confirm">Cerrar Sesión</a></td></tr></tbody></table>
"""#, "sesiones", "datos_usuario")
        XCTAssertEqual(Block.heading("Activas"), sessions.blocks[0])
        XCTAssertEqual([Link("Cerrar Sesión", "\(course)sesiones?accion=cerrar&id=5", needsConfirmation: true)], sessions.blocks[1].item!.links)
    }

    func testRepeatedStatisticsAreShownOnce() throws {
        let section = #"<h1>Prom.</h1><table class="detalle"><tbody><tr><th>Promedio</th><td>4.9</td></tr></tbody></table>"#
        XCTAssertEqual(2, page(section + section).blocks.count)
        XCTAssertEqual(4, page(section + section.replacingOccurrences(of: "Prom.", with: "P1")).blocks.count)
    }

    func testRoutes() throws {
        for path in ["foro/", "foro/o/12", "notas/alumno?x=1", "", "calendario/evento", "historial/", "encuestas/"] { XCTAssertTrue(SiteRoutes.isNative(course + path), path) }
        for path in ["calendario/", "encuestas/o/1", "asistencias2/attendance_take?id=1", "material_docente/bajar?id=1", "integrantes/postular"] { XCTAssertFalse(SiteRoutes.isNative(course + path), path) }
        XCTAssertTrue(SiteRoutes.isNative("https://www.u-cursos.cl/ingenieria/2/"))
        XCTAssertFalse(SiteRoutes.isNative("https://www.u-cursos.cl/"))
        XCTAssertFalse(SiteRoutes.isNative("https://example.com/foro/"))
        XCTAssertFalse(SiteRoutes.isNative("https://www.u-cursos.cl.example.com/foro/"))
        XCTAssertTrue(SiteRoutes.isDownload("\(course)datos_curso/bajar_programa?id=1"))
    }

    func testTestsListSaysHowEachOneIs() throws {
        let item = page(
            #"""
<table><thead><tr><th>Nº</th><th>Test</th><th>Estado</th></tr></thead><tbody><tr><td>1</td><td><a href="responder?id=5">Test 1</a></td>
               <td><h1>Finalizado <div class="pill warn">Entrega Incompleta</div> <em>1 preguntas sin responder</em></h1><h2>Desde hoy hasta mañana</h2></td></tr></tbody></table>
"""#,
            "tests/", "tests"
        ).blocks.single.item!
        XCTAssertEqual("Test 1", item.title)
        XCTAssertEqual("\(course)tests/responder?id=5", item.url)
        XCTAssertEqual("Finalizado · 1 preguntas sin responder\nDesde hoy hasta mañana", item.subtitle)
        XCTAssertEqual([Pill("Entrega Incompleta", Tone.warn)], item.pills)
    }

    func testFinishedTestReview() throws {
        let url = "\(course)tests/preguntas_revisar?id=5"
        let p = try PageParser.parse(
            #"""
<html><head><title>Test 1</title></head><body class="mdc-typography ucursos"><span class="mdc-toolbar__title">Test de prueba&nbsp;</span><main class="revisar"><form method="post"><input type="hidden" name="id" value="5">
               <nav><button name="to" value="1" class="mdc-tab mdc-tab--active"><i>o</i><span class="mdc-tab__icon-text">Pagina 1</span></button>
               <button name="to" value="2" class="mdc-tab"><i>o</i><span class="mdc-tab__icon-text">Pagina 2</span></button></nav>
               <div class="preg-wrap alternativa"><section class="posicion"><h2>Pregunta</h2><h1><small>#</small>1</h1></section>
               <div class="pregunta-pregunta"><p>¿Cuál?</p></div>
               <div class="mdc-form-field"><input type="radio" value="0" checked disabled><label>A) Una</label></div>
               <div class="mdc-form-field"><input type="radio" value="1" disabled><label>B) Otra <em>2 puntos</em></label></div>
               <div class="revisar"><span><em>0</em> puntos</span></div></div>
               <div class="preg-wrap desarrollo"><section class="posicion"><h1><small>#</small>2</h1></section><div class="pregunta-pregunta">¿Por qué?</div>
               <div class="mdc-card__subtitle">Porque sí</div><div class="revisar conpuntos"><span><em>2</em> puntos</span></div>
               <section class="comentarios"><p><em>Comentarios:</em> </p></section></div></form></main></body></html>
"""#, url
        )
        XCTAssertEqual([Tab(label: "Pagina 1", url: "\(url)&pag=1", isSelected: true), Tab(label: "Pagina 2", url: "\(url)&pag=2", isSelected: false)], p.tabs)
        XCTAssertEqual("Test de prueba", p.place.title)
        let (choice, written) = pair(p.blocks.map { $0.question! })
        XCTAssertEqual("#1", choice.number)
        XCTAssertEqual([Answer(text: "A) Una", points: "", isChosen: true), Answer(text: "B) Otra", points: "2 puntos", isChosen: false)], choice.options)
        XCTAssertEqual("0 puntos", choice.points)
        XCTAssertEqual(Tone.wrong, choice.tone)
        XCTAssertEqual("Porque sí", written.answer)
        XCTAssertEqual(Tone.ok, written.tone)
        XCTAssertEqual("", written.comments)
    }

    func testPeerReviewResults() throws {
        let (charts, item) = pair(page(
            #"""
<div class="chart"><canvas id="c1"></canvas></div><script>new Chart( 'c1', {"type":"radar","data":{"labels":["P1","P2","P3"],"datasets":[
               {"label":"Persona","data":[5,4,3],"borderColor":"rgba( 43,131,207, 1)"}]},"options":{"scale":{"ticks":{"min":1,"max":5}}}} );</script>
               <table><thead><tr><th>Nº</th><th>Pregunta</th><th>Respuestas</th><th>Promedio</th></tr></thead><tbody><tr><td>1</td><td>Participó</td>
               <td><div class="likert"><div style="flex:4"></div><div style="flex:3;background-color:#0571b0" title="Muy de Acuerdo: 3"></div></div></td><td>Muy de Acuerdo</td></tr></tbody></table>
"""#,
            "coevaluaciones/detalle?id=1", "coevaluaciones"
        ).blocks)
        let chart = charts.charts!.single
        XCTAssertEqual(Series(name: "Persona", values: [5, 4, 3], tone: .info), chart.series.single)
        XCTAssertEqual(5, chart.max)
        XCTAssertEqual([Part(label: "Muy de Acuerdo", amount: 3, color: 0x0571B0)], item.item!.parts)
        XCTAssertEqual([Cell("Muy de Acuerdo", "3"), Cell("Promedio", "Muy de Acuerdo")], item.item!.cells)
    }

    func testPieChartOfTheUsersTasks() throws {
        let shares = page(
            #"""
<table class="detalle"><tbody><tr><th>Resumen</th><td><div class="viz" id="v1"></div><script>x( 'v1', function() {
               new google.visualization.DataTable( { cols: [{"type":"string","label":""},{"type":"number","label":0}] } ); data.addRows( [[" Entregada",16],[" Cerrada",11]] );
               var chart = new google.visualization.PieChart( n ); var options = {"colors":["#44cc44","#cc4444"]}; } );</script></td></tr></tbody></table>
"""#,
            "tareas_usuario/", "tareas_usuario"
        ).blocks.single.shares!
        XCTAssertEqual(["Resumen", "27"], [shares.label, shares.value])
        XCTAssertEqual([share("Entregada", 16, .ok), share("Cerrada", 11, .wrong)], shares.shares)
    }

    func testGradePage() throws {
        let list = page(
            #"""
<table><thead><tr><th>Evaluación</th><th>P1</th><th>Prom.</th></tr></thead><tr class="separador"><td colspan="0">Controles</td></tr><tbody>
               <tr class="nuevo"><td><h1>Control 1 <a class="opcion stats" href="?id_evaluacion=7&escala=0&_modal=1#estadisticas"><span class="tooltip">Estadísticas</span></a></h1><h2>12 Sep</h2></td>
               <td><h1><span class="wrong">3.4</span></h1><h2>1/1</h2></td><td><h1 class="strong"><span class="wrong">3.4</span></h1><h2 class="hover">
               <form id="correo_1" action="\#(course)correo/mensaje" method="post"><input type="hidden" name="c[tema]" value="Consulta"><a href="javascript:x()">Consultar...</a></form></h2></td></tr></tbody></table>
"""#,
            "notas/alumno", "notas"
        )
        let item = list.blocks.last!.item!
        XCTAssertEqual([], item.links)
        XCTAssertEqual("\(course)notas/alumno?id_evaluacion=7&escala=0", item.url)
        XCTAssertEqual(item, Grades.find(item.url!, in: list))
        XCTAssertNil(Grades.find("\(course)notas/alumno?id_evaluacion=0&escala=1", in: list))

        let chart = Block.charts([])
        let mean = Block.field(Field(label: "Promedio", html: "3.5"))
        let other = Block.field(Field(label: "Promedio", html: "3.0"))
        var detailed = item
        detailed.detail = "Bien&lt;br /&gt;hecho"
        let blocks = Grades.page(detailed, statistics: [Block.heading("P1"), other, chart, Block.heading("P2"), mean, chart, Block.heading("Prom."), mean, chart], statisticsLabel: "Estadísticas", detailLabel: "Detalle")
        let top = blocks.first!.grade!
        XCTAssertEqual(["Control 1", "Controles", "12 Sep"], [top.title, top.category, top.date])
        XCTAssertEqual(Cell("Prom.", "3.4", Tone.wrong), top.value)
        XCTAssertEqual("\(course)correo/mensaje", top.consult?.url)
        XCTAssertEqual([FormValue("c[tema]", "Consulta")], top.consult?.post)
        XCTAssertEqual([chart, Block.heading("Estadísticas"), mean, Block.heading("Detalle"), Block.text(html: "Bien<br>hecho"), Block.heading("P1"), chart, other], Array(blocks.dropFirst()))
    }

    func testGradesOfTheClass() throws {
        let p = try PageParser.parse(
            #"""
<h3 id="estadisticas">Estadísticas para Control 1</h3><div class="stats"><h1>P1 (1/4)</h1><table class="detalle"><tbody><tr><th>Promedio</th><td>3.5</td></tr></tbody></table>
               <div class="sub"><div class="viz chart" id="v1"><span class="espera"></span></div><script>x( 'v1', function() {
               var data = new google.visualization.DataTable( { cols: [{"type":"string","label":""},{"type":"number","label":"curso"},{"type":"number","label":"estudiante"}] } );
               data.addRows( [[" [1,2[",1,null],[" [2,3[",null,9],[" [6,7]",0,null]] ); var chart = new google.visualization.BarChart( n ); } );</script></div></div>
"""#,
            "\(course)notas/alumno?id_evaluacion=1&_modal=1"
        )
        XCTAssertEqual("Estadísticas para Control 1", p.place.title)
        let chart = p.blocks.last!.charts!.single
        XCTAssertTrue(chart.isHistogram)
        XCTAssertEqual(["[1,2[", "[2,3[", "[6,7]"], chart.names)
        XCTAssertEqual([[1, 0, 0], [0, 9, 0]], chart.series.map { $0.values })
    }

    func testAttendanceCountsOfAClass() throws {
        let item = page(
            #"""
<table><thead><tr><th>Nº</th><th>Título</th><th>Asistida</th><th>Atraso</th><th>Inasistencia</th></tr></thead><tbody><tr><td>1</td><td><h1><a href="asistencia?id=1">Clase 1</a></h1></td>
               <td class="ok"><h1>50</h1></td><td class="warn"><h1>0</h1></td><td class="wrong"><h1>51</h1></td></tr></tbody></table>
"""#, "asistencias2/", "asistencias2"
        ).blocks.single.item!
        XCTAssertEqual([Part(label: "Asistida", amount: 50, tone: .ok), Part(label: "Inasistencia", amount: 51, tone: .wrong)], item.parts)
        XCTAssertNil(item.value)
    }

    func testVisibilityOfAGroupsSections() throws {
        let form = page(
            #"""
<form method="post"><table><thead><tr><th>Nº</th><th class="group">Categoría</th><th>Servicio</th><th>Visibilidad</th></tr></thead><tbody>
               <tr><td>1</td><td>Académico</td><td><h1>Enlaces</h1><h2>Enlaces a sitios.</h2></td><td><select name="v[3]"><option value="1">Grupo</option><option value="0" selected>Desactivado</option></select></td></tr>
               <tr><td>2</td><td>Académico</td><td><h1>Material</h1></td><td><select name="v[5]"><option value="1">Grupo</option></select></td></tr></tbody></table>
               <input type="submit" value="Guardar"></form>
"""#, "servicios_comunidades/visibilidades", "servicios_comunidades"
        ).blocks.single.form!
        XCTAssertTrue(form.isComplete)
        XCTAssertEqual(["Académico", "Enlaces", "Material"], form.fields.map { $0.label })
        let links = form.fields[1].asChoice!
        XCTAssertEqual(["0", "Enlaces a sitios."], [links.selected, links.note])
    }

    func testFormWithControlsAllOverARowIsLeftToTheSite() throws {
        let form = page(#"<form method="post"><table><tr><td><input type="checkbox" name="a" value="1"></td><td><input type="text" name="b"></td></tr></table><input type="submit" value="Guardar"></form>"#)
        XCTAssertFalse(form.blocks.single.form!.isComplete)
    }

    func testFormWithAnUnknownUploadIsLeftToTheSite() throws {
        let form = page(#"<form method="post"><table><tr><th>Archivo</th><td><input type="hidden" name="_file2" value="1"><input type="hidden" name="archivo"></td></tr></table><input type="submit" value="Enviar"></form>"#)
        XCTAssertFalse(form.blocks.single.form!.isComplete)
    }

    func testGroupsAreNativeAndHaveAHistoryOfTheirOwn() throws {
        let group = "\(course)grupos/1/8/"
        XCTAssertTrue(SiteRoutes.isNative(group))
        XCTAssertTrue(SiteRoutes.isNative("\(course)tests/preguntas_revisar?id=5&pag=2"))
        XCTAssertFalse(SiteRoutes.isNative("\(course)tests/preguntas?id=5"))
        let sections = SitePlace.withHistory([SitePlace.Section(label: "Foro", url: "\(group)foro/", icon: nil, isSelected: true)], "Historial")
        XCTAssertEqual("\(group)historial/", sections[1].url)
    }

    func testCoursesHaveTheIconOfTheRole() throws {
        func row(_ cargo: String, _ title: String) -> String { #"""
<tr class="curso"><td class="objetoflex"><div class="cargo\#(cargo)"><img src="https://static.u-cursos.cl/imglocal/instituciones/x.svg" class="icono"></div>
            <div><h1><a href="https://www.u-cursos.cl/x/2026/2/\#(title)/1/">\#(title)</a></h1><h2>\#(title)-1</h2></div></td></tr>
"""# }
        let page = try PageParser.parse(
            #"""
<html><body class="logeado"><div id="body" class="ucursos todos_cursos focus"><table><tbody>
               \#(row(" cargo-alumno", "XX1001"))\#(row(" cargo-ayudante", "XX1002"))\#(row("", "XX1003"))</tbody></table></div></body></html>
"""#,
            "https://www.u-cursos.cl/usuario/0a/todos_cursos/"
        )
        XCTAssertEqual(
            ["https://static.u-cursos.cl/images/cargos/alumno.svg", "https://static.u-cursos.cl/images/cargos/ayudante.svg", "https://static.u-cursos.cl/imglocal/instituciones/x.svg"],
            page.blocks.compactMap(\.item).map { $0.icon }
        )
    }

    func testSemestersFold() throws {
        let page = try PageParser.parse(
            #"""
<html><body class="logeado"><div id="body" class="ucursos cursos_departamento focus"><ul>
               <li id="2026.3"><a href="?id=2026.3#2026.3">Verano 2026</a><ul><li><a href=".?_hook=periodo&amp;periodo=2026.3&amp;departamento=1">Departamento A</a></li></ul></li>
               <li id="2026.2"><a href="?id=2026.2#2026.2">Primavera 2026</a></li></ul></div></body></html>
"""#,
            "https://www.u-cursos.cl/x/2/cursos_departamento/indice"
        )
        let (open, closed) = pair(page.blocks.map { $0.fold! })
        XCTAssertEqual("Verano 2026", open.text)
        XCTAssertEqual(true, open.isOpen)
        let row = open.rows!.single.item!
        XCTAssertEqual("Departamento A", row.title)
        XCTAssertEqual("https://www.u-cursos.cl/x/2/cursos_departamento/?_hook=periodo&periodo=2026.3&departamento=1", row.url)
        XCTAssertEqual(true, row.isNested)
        XCTAssertEqual(Fold(text: "Primavera 2026", url: "https://www.u-cursos.cl/x/2/cursos_departamento/indice?id=2026.2", isOpen: false), closed)
    }

    func testPagesAboutTheSite() throws {
        let all = page(
            #"""
<div class="mascota mascota-ok"></div><div><a href="https://example.com/s" class="button info"><span class="fa-brands fa-whatsapp"></span> Stickers</a>
               <a href="https://example.com/x" class="button info"><span class="fa-brands fa-x-twitter"></span> Noticias</a><a href="https://example.com/" class="button info">Sitio</a></div>
               <div class="servicios"><div class="servicio"><img src="/d/blog.png" /><h1>Blogs</h1><p>Publica.</p></div></div>
               <ul><li>2017: El <a href="https://example.com/">Centro</a> se separa.</li><li><a href="https://example.com/f">Facultad</a></li></ul><div><img src="/d/images/mascota/x.png" /></div>
"""#, "paginas/rrss", "paginas"
        ).blocks
        XCTAssertEqual(Block.doodle("https://www.u-cursos.cl/d/images/mascota/ucursos_ok.svg"), all.first)
        XCTAssertEqual(Block.doodle("https://www.u-cursos.cl/d/images/mascota/x.png"), all.last)
        let rows = Array(all.dropFirst().dropLast())
        XCTAssertEqual(["Stickers", "Noticias", "Sitio"], rows.prefix(3).map { $0.item!.title })
        XCTAssertEqual([.whatsapp, .x, .link], rows.prefix(3).map { $0.item!.brand })
        XCTAssertEqual(Item(title: "Blogs", subtitle: "Publica.", icon: "https://www.u-cursos.cl/d/blog.png"), rows[3].item)
        XCTAssertTrue(rows[4].text!.hasPrefix("• 2017: El <a"))
        XCTAssertEqual("Facultad", rows[5].item!.title)
        XCTAssertEqual(6, rows.count)
        XCTAssertTrue(SiteRoutes.isNative("https://www.u-cursos.cl/m/paginas/terms"))
        XCTAssertFalse(SiteRoutes.isNative("https://www.u-cursos.cl/dev/paginas/contacto"))
    }
}
