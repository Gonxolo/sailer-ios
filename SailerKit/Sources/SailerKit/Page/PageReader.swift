import Foundation
import SwiftSoup

/// Goes through one page for `PageParser`.
final class PageReader {
    private let url: String
    private let body: Element
    // The site's own name for it: `<div id="body" class="ucursos foro focus-dark">`.
    private let module: String
    private let place: SitePlace
    // Who has read a mail: the address is in a script, to be ended with the message's id.
    private let readers: String?
    // How grades are written is in a script too.
    private let scale: GradeScale?
    private var roster: Roster?

    private var tabs: [Tab] = []
    private var actions: [Link] = []
    private var blocks: [Block] = []
    private var next: String?
    private var replyForm: SiteForm?
    private var conversation: [Post]?
    private var charts: [String: Block] = [:]

    init(_ doc: Document, _ url: String) {
        self.url = url
        body = doc.first("#body") ?? doc.body() ?? doc
        module = body.classes.first { $0 != "ucursos" && !$0.hasPrefix("focus") && !$0.hasPrefix("classic") } ?? ""
        place = PageParser.place(doc)
        let scripts = doc.all("script").map(\.script)
        readers = scripts.lazy.compactMap { Self.readersURL.find($0)?[1] }.first
        scale = scripts.lazy.compactMap(GradeScale.of).first
        charts = ChartReader.extract(body)
    }

    func read() -> SitePage {
        let html = body.inner
        let posters = html.contains("appendAfiches") ? Self.posterList.findAll(html).last?[1] : nil
        let pdf = body.first("object[type=application/pdf][data]")?.address("data") ?? ""
        let contents = Archive.address(html, url)
        if let main = body.first("main.revisar") { return review(main) }
        clean()
        if let posters { blocks += PageParser.posters(posters, url) }
        // A pop-up on the site: without the title of a page.
        let subject = text(body.first("h3#estadisticas"))
        var place = place
        if !subject.isEmpty, place.title.isEmpty { place.title = subject }
        walk(body)
        // An open conversation comes inside its forum's list: only it is shown, not what goes around it.
        if let conversation {
            return SitePage(url: url, module: module, place: place, blocks: conversation.map(Block.post), replyForm: replyForm)
        }
        return SitePage(
            url: url, module: module, place: place, tabs: tabs, actions: actions, blocks: preview(profile(tidy(blocks)), pdf),
            next: next, replyForm: replyForm, contents: contents, roster: roster
        )
    }

    func people() -> [Person] { body.all("li").compactMap(person) }

    /// A finished test's answers, a page of questions per tab. It's an application of its own, without the site's markup.
    private func review(_ main: Element) -> SitePage {
        let id = main.first("input[name=id]")?["value"] ?? ""
        let pages = main.all("nav button[name=to]").map { button in
            Tab(label: text(button.first(".mdc-tab__icon-text")).orNil ?? button["value"],
                url: url.before("?") + "?id=\(id)&pag=" + button["value"], isSelected: button.has("mdc-tab--active"))
        }
        let questions = main.all(".preg-wrap").map { e -> Block in
            let points = e.first(".revisar")
            let comments = e.first(".comentarios")?.twin()
            comments?.first("em")?.delete()
            return .question(Question(
                number: text(e.first(".posicion h1")).replacingOccurrences(of: " ", with: ""),
                html: e.first(".pregunta-pregunta").map { rich($0) } ?? "",
                options: e.all(".mdc-form-field").map { option in
                    let label = option.first("label")
                    let worth = text(label?.first("em"))
                    label?.delete("em")
                    return Answer(text: text(label), points: worth, isChosen: option.first("input[checked]") != nil)
                },
                answer: e.first(".mdc-card__subtitle").map { rich($0) } ?? "",
                points: text(points),
                tone: text(points).isEmpty ? .none : points?.has("conpuntos") == true ? .ok : .wrong,
                comments: comments.flatMap { text($0).isEmpty ? nil : rich($0) } ?? ""
            ))
        }
        var place = place
        if let title = text(body.first(".mdc-toolbar__title")).orNil { place.title = title }
        return SitePage(url: url, module: "tests", place: place, tabs: pages, blocks: questions)
    }

    // --- Cleaning ---

    private func clean() {
        // The site renders dates (and some words) once per screen size.
        body.delete(".only-excel")
        for e in body.all(".only-movil") {
            let long = (e.parent()?.kids ?? []).filter { $0 !== e && $0.has("no-movil") && $0.tag == e.tag }
            // A list only has room for the day; a page about one thing also says the hour.
            if !long.isEmpty, e.nearest("table.detalle, table.form") != nil, e.nearest(Self.comments) == nil { e.delete() } else { long.forEach { $0.delete() } }
        }
        for e in body.all("em.ok:has(.tooltip)") {
            let pill = makeElement("div", class: "pill ok", in: url)
            _ = try? pill.text("✓ " + text(e))
            e.swap(for: pill)
        }
        for e in body.all("td[rowspan]:has(.viz)") { _ = try? e.addClass(Self.chart) }
        body.delete("script, style, noscript, .viz, .oauth, .sidebar, .mce, object, .lista, .numeracion, .espera")
        // An embedded video becomes a link to it.
        for e in body.all("iframe[src]") {
            let src = e.address("src")
            if src.isEmpty { e.delete(); continue }
            let a = makeElement("a", in: url)
            a.set("href", src)
            _ = try? a.text(src.before("?"))
            e.swap(for: a)
        }
    }

    /// The PDF's preview goes under the file's title.
    private func preview(_ blocks: [Block], _ pdf: String) -> [Block] {
        guard SiteRoutes.isSite(pdf) else { return blocks }
        let at = blocks.firstIndex { $0.post?.id == PageParser.header }
        let name = at.flatMap { blocks[$0].post?.title } ?? ""
        var result = blocks
        result.insert(.preview(Preview(url: pdf, name: name)), at: at.map { $0 + 1 } ?? 0)
        return result
    }

    /// On someone's page, their photo and the details after it as one.
    private func profile(_ blocks: [Block]) -> [Block] {
        guard module == "datos_usuario", let head = blocks.first?.post, head.id == PageParser.header, head.html.isEmpty, let person = head.person else { return blocks }
        let fields = blocks.dropFirst().prefix { $0.field != nil }.compactMap(\.field)
        return [.profile(person, fields)] + blocks.dropFirst(1 + fields.count)
    }

    /// Merges and drops what's left empty once the page's scripts and buttons are gone.
    private func tidy(_ all: [Block]) -> [Block] {
        var blocks = all
        // A blog entry's or a news item's page has its title apart from its text.
        if let i = blocks.firstIndex(where: { $0.post?.id == PageParser.header }), var head = blocks[i].post,
           let content = blocks[safe: i + 1]?.post, content.title.isEmpty, content.person == nil {
            head.html = [head.html, content.html].joinedFilled("<br>")
            blocks[i] = .post(head)
            blocks.remove(at: i + 1)
        }
        // The statistics of a grade with a single question come twice.
        var start = blocks.firstIndex(where: \.isHeading)
        while let from = start {
            guard let to = blocks[(from + 1)...].firstIndex(where: \.isHeading) else { break }
            let size = to - from
            if from + size * 2 <= blocks.count, blocks[from..<to] == blocks[to..<(to + size)] { blocks.removeSubrange(to..<(to + size)) } else { start = to }
        }
        return blocks.enumerated().filter { at, block in
            switch block {
            case .heading(let text): !text.isEmpty && blocks[safe: at + 1].map { !$0.isHeading } == true
            case .text(let html, _): !html.trimmed.isEmpty
            default: true
            }
        }.map(\.element)
    }

    // --- The page's pieces ---

    private func walk(_ parent: Element) {
        var inline = ""
        func flush() {
            let html = Self.edgeBreaks.replace(inline.trimmed, "").trimmed
            inline = ""
            if html.isEmpty { return }
            let doc = readHTML(html)
            if ((try? doc.text()) ?? "").contains(where: { $0.isLetter || $0.isNumber }) || doc.first("img") != nil { blocks.append(.text(html: html)) }
        }
        for node in Array(parent.getChildNodes()) {
            if let text = node as? TextNode {
                inline += (try? text.outerHtml()) ?? ""
                continue
            }
            guard let e = node as? Element else { continue }
            if e.has("papelera") {
                actions.append(Link(text(e), e.address("href")))
                continue
            }
            if Self.inline.contains(e.tag), !e.has("boton"), e.first(".boton, form, table, ul") == nil {
                if e.tag != "a" || !PageParser.isScript(e) { inline += PageParser.richHTML(e, outer: true) }
                continue
            }
            flush()
            block(e)
        }
        flush()
    }

    private func block(_ e: Element) {
        let style = e["style"].replacingOccurrences(of: " ", with: "")
        switch true {
        case e.id() == "formulario" && e.first("#id_mensaje") != nil: replyForm = e.first("form").map { form($0) }
        case ChartReader.isCounts(e): blocks += ChartReader.bars(e)
        case ChartReader.isChart(e): if let chart = charts[e.id()] { blocks.append(chart) }
        case style.contains("display:none") && e.first("form") == nil: return
        // Loading grades from a file: hidden until asked for, and only there.
        case module == Self.grades && e.fits(".importar.toggleable, ul.upload"): return
        case module == Self.acts && e.fits("form.filtros"): return
        case module == Self.acts && e.fits("div.caja"): instructions(e)
        case module == Self.attendance && e.fits("div.objetoflex"): student(e)
        case e.has("stats-flex"):
            for it in e.kids { blocks.append(.field(Field(label: text(it.first("p")), html: text(it.first("strong")).asHTML))) }
        case e.fits("dl.iconos"): icons(e)
        // It says there's nothing to see, or is only there to greet: then its picture is in the site's styles.
        case module == Self.pages && e.has("mascota") && text(e).isEmpty:
            let mood = e.classes.first { $0.hasPrefix("mascota-") }?.without(prefix: "mascota-")
            blocks.append(.doodle("https://www.u-cursos.cl/d/images/mascota/ucursos\(mood == nil || mood == "info" ? "" : "_" + mood!).svg"))
        case module == Self.pages && text(e).isEmpty && e.all("img").count == 1 && e.first("img")!["src"].contains("/mascota/"):
            blocks.append(.doodle(e.first("img")!.address("src")))
        case e.has("mascota"): blocks.append(.empty(text(e)))
        case module == Self.pages && e.kids.count > 1 && e.kids.allSatisfy { $0.fits("a.button[href]") }:
            for a in e.kids { blocks.append(.item(Item(title: text(a), url: a.address("href"), brand: brand(a)))) }
        case module == Self.pages && e.has("servicio"):
            blocks.append(.item(Item(title: text(e.first("h1")), subtitle: text(e.first("p")), icon: e.first("img")?.address("src"))))
        case e.fits("ul.modulo, ul.submodulo"):
            let links = e.all("> li > a[href]").filter { !PageParser.isScript($0) }
            // An item's own tabs ("Detalle", "Editar") matter more than its section's.
            if e.has("submodulo"), !links.isEmpty { tabs.removeAll() }
            tabs += links.map { Tab(label: text($0), url: $0.address("href"), isSelected: $0.parent()?.has("sel") == true) }
        case e.fits("ul.paginas"): next = next ?? e.first("li.siguiente a[href]")?.address("href")
        case e.has("boton"): button(e)
        case e.tag == "form": formElement(e)
        case e.id() == "filtros" || e.fits("div.filtros"): links(e)
        case e.fits("div[id^=raiz_]"): thread(e)
        case e.fits("div.post"): post(e)
        case e.fits("div.msg"): mail(e)
        case e.has("comunidad"): community(e)
        case e.has("album"): album(e)
        case e.has("avatars"): photos(e)
        case e.fits("div.resultado"): result(e)
        case e.fits("div.objeto"): header(e)
        case e.fits("ul.alternativas"): poll(e)
        case e.tag == "table": table(e)
        case e.tag == "ul" || e.tag == "ol": list(e)
        case e.tag == "a": if !e.has("filtrar") { walk(e) }
        case Self.headings.contains(e.tag) || e.fits("p.resultado"): blocks.append(.heading(heading(e)))
        case e.fits("p, .info, .warn, .wrong, .ok, .box, pre, blockquote"): notice(e)
        default: walk(e)
        }
    }

    /// The rules of the grades' certificate, folded: they're longer than the list below.
    private func instructions(_ e: Element) {
        for title in e.all("> h2") {
            let rules = (title.next()?.all("> li") ?? []).map { Block.text(html: "• " + rich($0)) }
            blocks.append(.fold(Fold(text: text(title), url: url.before("#") + "#" + text(title), rows: rules, isOpen: false)))
        }
    }

    /// Whose attendance the page is about.
    private func student(_ e: Element) {
        let name = text(e.first("h2")).orNil ?? text(e.first("h1"))
        blocks.append(.post(Post(id: PageParser.header, person: Person(name, avatar: e.first("img.foto, img.avatar")?.address("src")))))
    }

    private func brand(_ a: Element) -> Brand {
        let icon = a.first("[class*=fa-]")?.classes ?? []
        return icon.contains("fa-x-twitter") ? .x : Brand.allCases.first { icon.contains("fa-" + $0.rawValue) } ?? .link
    }

    /// What can be set up in a course: an icon, a link and what it's for.
    private func icons(_ e: Element) {
        for dt in e.all("dt") {
            guard let a = dt.first("a[href]") else { continue }
            let about = dt.next().flatMap { $0.tag == "dd" ? $0 : nil }
            let state = text(about?.first(".box"))
            about?.delete(".box")
            blocks.append(.item(Item(title: text(a), url: a.address("href"), subtitle: [text(about), state].joinedFilled("\n"), icon: dt.first("img")?.address("src"))))
        }
    }

    // "Detalle <em>8</em>": how many follow.
    private func heading(_ e: Element) -> String {
        let count = text(e.first("> em"))
        guard Self.isNumber(count) else { return text(e) }
        let copy = e.twin()
        copy.delete("> em")
        return "\(text(copy)) (\(count))".trimmed
    }

    private func notice(_ e: Element) {
        if e.first("table, form, ul.objetos, .boton") != nil { return walk(e) }
        if !text(e).isEmpty || e.first("img") != nil { blocks.append(.text(html: rich(e), tone: PageParser.tone(e))) }
    }

    private func button(_ e: Element) {
        let href = e.address("href")
        let label = text(e)
        // "Borrar" shows even while there's nothing to delete yet.
        if e.tag != "a" || PageParser.isScript(e) || label.isEmpty || Self.emptyID.isIn(href) { return }
        actions.append(Link(label, href, needsConfirmation: e.has("confirm") || e.has("borrar")))
    }

    // A block of links that filter the page (news categories).
    private func links(_ e: Element) {
        let current = url.before("#")
        let options = e.all("a[href]").filter { !PageParser.isScript($0) }.map { a in
            Tab(label: text(a), url: a.address("href"), isSelected: a.address("href") == current)
        }
        if options.count < 2 { return }
        blocks.append(.filter("", [Tab(label: "", url: current.before("?"), isSelected: !options.contains(where: \.isSelected))] + options))
    }

    // --- Tables ---

    private func table(_ table: Element) {
        let isDetails = table.has("detalle") || table.has("form") || table.first("> tbody > tr > th") != nil
        if let shares = shares(table) { blocks.append(.shares(shares)) } else if table.id() == Self.submissionList { submissions(table) } else if isDetails { details(table) } else { rows(table) }
    }

    /// A table with a pie chart of its first rows, in a cell as tall as all of them.
    private func shares(_ table: Element) -> Shares? {
        let rows = table.all("> tbody > tr")
        guard let chart = rows.first?.all("> td[rowspan]").last, chart.has(Self.chart), let count = Int(chart["rowspan"]) else { return nil }
        var shares: [Share] = []
        for row in rows.prefix(count) {
            let number = text(row.first("> td")?.first("h1"))
            guard let amount = Double(number.replacingOccurrences(of: ",", with: ".")) else { return nil }
            let label = row.first("> th")
            shares.append(Share(label: text(label), amount: amount, text: number, tone: PageParser.tone(label)))
        }
        let rest = rows.dropFirst(count)
        let foot = rest.filter { $0.has("foot") }
        guard foot.count == 1, let main = foot.first else { return nil }
        return Shares(
            label: text(main.first("> th")), value: text(main.first("> td h1")), shares: shares,
            totals: rest.filter { !$0.has("foot") }.map { Cell(text($0.first("> th")), text($0.first("> td"))) },
            notes: main.all("> td h2").map { text($0).replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: " )", with: ")") }
        )
    }

    private func details(_ table: Element) {
        for row in table.all("> tbody > tr") {
            let label = text(row.first("> th"))
            if let img = row.first("> th.avatar img") {
                blocks.append(.post(Post(id: PageParser.header, person: Person(img["alt"], avatar: img.address("src")))))
            }
            guard let value = row.first("> td") else { continue }
            if row.has("separador") {
                blocks.append(.heading(text(value)))
                continue
            }
            if let place = value.first("div"), ChartReader.isChart(place), let chart = charts[place.id()] {
                if case .shares(var shares) = chart {
                    shares.label = label
                    blocks.append(.shares(shares))
                } else { blocks.append(chart) }
                continue
            }
            // "Compartir" is in the app's own menu.
            if value.first("ul.social") != nil { continue }
            let files = value.all("a.file, a.download")
            if !files.isEmpty {
                for file in files { blocks.append(.item(Item(title: text(file).orNil ?? file["data-name"], subtitle: label, download: file.address("href")))) }
                continue
            }
            if value.first("li.objetoflex") != nil {
                // "y 82 más...": brings the whole list.
                let more = value.all("li:not(.objetoflex) a[href]").lazy.compactMap { a in
                    PageParser.scriptURL.find(a["href"]).map { Link(self.text(a), self.resolve(a, $0[1])) }
                }.first
                var people: [Person] = []
                var rest: [String] = []
                for li in value.all("li") {
                    if li.has("objetoflex"), let person = person(li) { people.append(person); continue }
                    let text = text(li)
                    if !text.isEmpty, text != more?.label { rest.append(text.asHTML) }
                }
                blocks.append(.field(Field(label: label, html: rest.joined(separator: "<br>"), people: people, more: more)))
                continue
            }
            if let list = value.first(Self.comments) {
                comments(label, list)
                continue
            }
            if value.first("a.status_on, a.status_off") != nil { continue }
            value.all(".boton[href]").forEach(button)
            value.delete(".boton, .stats")
            // A course's name and code are the same every year: its link tells which one it is.
            if let semester = (value.first("h1 a[href]")?.address("href")).flatMap(PageParser.semester) { _ = try? value.first("h2")?.appendText(" · " + semester) }
            if !text(value).isEmpty || value.first("img") != nil { blocks.append(.field(Field(label: label, html: rich(value)))) }
        }
    }

    /// What people wrote under a blog entry, as messages of their own.
    private func comments(_ label: String, _ list: Element) {
        let comments = list.all("> li").compactMap { li -> Block? in
            guard let content = li.first(".texto") else { return nil } // The box to write one.
            return .post(Post(id: li.id(), person: person(li), date: text(li.first("h2")), html: rich(content.first(".ta") ?? content)))
        }
        if comments.isEmpty { return }
        blocks.append(.heading("\(label) (\(comments.count))"))
        blocks += comments
    }

    private struct Column { let label: String, isMain: Bool, isSkipped: Bool }

    private func rows(_ table: Element) {
        let heads = table.all("> thead > tr").last?.all("> th") ?? []
        let columns = heads.map { th in
            let label = text(th.first("h1") ?? th)
            return Column(
                label: label, isMain: th.has("responsive-main"),
                isSkipped: th.has("no-movil") || th.has("nodownload") || th.has("opciones") || Self.numberColumn.matches(label)
            )
        }
        // Whoever makes the evaluations has their category in a column.
        let isMine = module == Self.grades && table.first("a.status_on, a.status_off") != nil
        let group = isMine ? table.all("> thead > tr > th").firstIndex { $0.has("group") } : nil
        var category = ""
        for row in table.all("> tbody > tr") {
            let cells = row.all("> td")
            if let group {
                if text(cells[safe: group]) != category {
                    category = text(cells[safe: group])
                    blocks.append(.heading(category))
                }
                cells[safe: group]?.empty()
            }
            if row.has("separador") {
                // How many rows follow: visible already.
                for em in row.all("em") where text(em).allSatisfy({ "0"..."9" ~= $0 }) { em.delete() }
                blocks.append(.heading(cells.map { text($0) }.joined(separator: " ").trimmed))
                continue
            }
            if cells.isEmpty { continue }
            let switches = module == "mis_canales" ? cells.flatMap { $0.all("a.status_on, a.status_off") } : []
            if !switches.isEmpty {
                blocks.append(.switches(text(cells.first), switches.compactMap { a in
                    guard let target = PageParser.scriptURL.find(a["href"])?[1] else { return nil }
                    let column = cells.firstIndex { cell in a.ancestors.contains { $0 === cell } } ?? -1
                    return Switch(label: columns[safe: column]?.label ?? "", isOn: a.has("status_on"), url: resolve(a, target))
                }))
                continue
            }
            blocks.append(.item(self.row(row, cells, columns)))
        }
        if module == Self.statistics {
            for row in table.all("> tfoot > tr") {
                var column = 0
                var cells: [Cell] = []
                for cell in row.all("> td") {
                    cells.append(Cell(columns[safe: column]?.label ?? "", text(cell)))
                    column += Int(cell["colspan"]) ?? 1
                }
                if let title = cells.first { blocks.append(.item(Item(title: title.text, cells: Array(cells.dropFirst())))) }
            }
        }
    }

    private func row(_ row: Element, _ cells: [Element], _ columns: [Column]) -> Item {
        let shown = cells.indices.filter { columns[safe: $0]?.isSkipped != true && cells[$0].first("> input[type=checkbox]") == nil }
        let isStated = Self.stated.contains(module)
        let mainIndex = shown.first { columns[safe: $0]?.isMain == true }
            // A test's state has a heading; its name, only a link.
            ?? shown.first { isStated && cells[$0].first("a[href]") != nil }
            ?? shown.first { cells[$0].first("h1") != nil }
            ?? shown.first ?? 0
        let main = cells[mainIndex]
        var grade: GradeInfo?
        if module == Self.grades, let a = row.first("a.stats[href*=id_evaluacion]") {
            let category = blocks.lazy.reversed().compactMap { if case .heading(let text) = $0 { text } else { nil } }.first ?? ""
            grade = GradeInfo(category: category, statistics: a.address("href"), consult: contact(row).first)
        }

        var person: Person?
        var date = ""
        var value: Cell?
        var others: [Cell] = []
        var state: [String] = []
        var parts: [Part] = []
        var pills = pills(main)
        for i in shown where i != mainIndex {
            let cell = cells[i]
            if cell.first("> a.salir.confirm") != nil { continue }
            let label = columns[safe: i]?.label ?? ""
            if cell.first("img.avatar, a.usuario") != nil, let writer = self.person(cell) {
                person = person ?? writer
                if date.isEmpty { date = text(cell.first("h2")) }
                continue
            }
            pills += self.pills(cell)
            cell.delete(".pill, form, .tooltip")
            if cell.first("a.status_on, a.status_off") != nil {
                if module == Self.grades, cell.first("a.status_off") != nil { pills.append(Pill("No \(label)".lowercased().capitalizedFirst, .warn)) }
                continue
            }
            if isStated, cell.first("h2") != nil {
                let notes = cell.all("h1 em").map { text($0) }
                cell.delete("h1 em")
                state.append(([text(cell.first("h1"))] + notes).joinedFilled(" · "))
                state.append(text(cell.first("h2")))
                continue
            }
            if let bar = cell.first("> .likert") {
                // Without a title it's only the space that centers it.
                parts = bar.all("> div[title]").map {
                    let title = $0["title"]
                    return Part(label: title.beforeLast(":").trimmed, amount: Double(title.afterLast(":").trimmed) ?? 0, color: ChartReader.color($0["style"]))
                }
                others += parts.map { Cell($0.label, String(Int($0.amount))) }
            }
            let head = cell.first("h1") ?? (cell.first("h2") == nil ? cell : nil)
            let headText = text(head).orNil ?? (cell.first("i.fa-check") != nil ? "✓" : "")
            var tone = PageParser.tone(cell)
            if tone == .none { tone = PageParser.tone(head?.first("span[class]")) }
            let whole = [headText, text(cell.first("h2"))].joinedFilled(" · ")
            if whole.isEmpty { continue }
            // Attendance: how each class went is all its row has to say.
            if head?.has("strong") == true || (module == Self.attendance && tone != .none) { value = Cell(label, headText, tone) } else { others.append(Cell(label, whole, tone)) }
        }
        // Whoever takes attendance sees how many there were of each, not how they did.
        let counts = module != Self.attendance ? [] : shown.filter { $0 != mainIndex && cells[$0].first("> h1") != nil }
            .map { Cell(columns[safe: $0]?.label ?? "", text(cells[$0]), PageParser.tone(cells[$0])) }
        if counts.count > 1, counts.allSatisfy({ Int($0.text) != nil }) {
            parts = counts.map { Part(label: $0.label, amount: Double($0.text)!, tone: $0.tone) }.filter { $0.amount > 0 }
            others = parts.map { Cell($0.label, String(Int($0.amount)), $0.tone) }
            value = nil
        }
        // "Cerrar Sesión": an action of the row, in a column of its own.
        let actions = row.all("> td > a.salir.confirm[href]").filter { !PageParser.isScript($0) }.map { Link(text($0), $0.address("href"), needsConfirmation: true) }
        var item = item(main, writer: person, date: date, pills: pills)
        if let grade { item.url = Grades.address(ofStatistics: grade.statistics) }
        item.grade = grade
        item.links = item.links.filter { $0.url != grade?.statistics } + actions
        item.subtitle = ([item.subtitle] + state).joinedFilled("\n")
        item.value = value
        item.cells = others
        item.parts = parts
        item.isUnread = row.has("nuevo") || row.has("new")
        return item
    }

    /// What the students handed in, to whoever reviews it.
    private func submissions(_ table: Element) {
        let columns = table.all("> thead > tr > th").map { th in
            let copy = th.twin()
            copy.delete(".opciones")
            return text(copy)
        }
        for row in table.all("> tbody > tr") {
            let cells = row.all("> td")
            guard let who = cells.first(where: { $0.first("h1") != nil }) else { continue }
            let file = row.first("a.file[href]")
            let times = cells.indices.filter { i in
                cells[i] !== who && cells[i].first("h1") != nil && file?.isIn(cells[i].all("a.file[href]")) != true
            }
            var person = person(who)
            person?.name = text(who.first("h1"))
            blocks.append(.item(Item(
                title: text(who.first("h1")), url: who.first("h1 a[href]")?.address("href"), subtitle: text(who.first("h2")), person: person,
                date: text(file), pills: pills(row),
                cells: times.map { Cell(columns[safe: $0] ?? "", text(cells[$0].first("h1")), PageParser.tone(cells[$0])) },
                download: file?.address("href")
            )))
        }
    }

    // --- Rows ---

    /// The item in `e`: its first `h1` is the title, `h2`s say more about it.
    private func item(_ e: Element, writer: Person? = nil, date: String = "", pills given: [Pill]? = nil) -> Item {
        let heading = e.first("h1")
        let star = star(e)
        let download = e.first("a.download[href]").flatMap { PageParser.isScript($0) ? nil : $0.address("href") }
        let site = e.first("a.hover[href^=http], a.link[href^=http]")?.address("href")
        // The user's groups in a course come last.
        let links = e.all("a.stats[href]").map { Link(text($0), $0.address("href")) } + contact(e) + e.all(".grupos a[href]").map { Link(text($0), $0.address("href")) }
        let detail = e.all("p.detalle, dl.detalle").map { d in
            d.all("dt").forEach { $0.rename("b") }
            d.all("dd").forEach { $0.rename("p") }
            return rich(d).trimmed
        }.joined(separator: "<br>")
        var image = e.first((module == Self.statistics ? "img.icono, " : "") + "h1 img.icono, .cargo > img.icono, h1 img.preview")?.address("src")
        // A course under its faculty's logo, the same in all of them: what the person is in it says more.
        if image?.contains("/instituciones/") == true { image = role(e)?.icon ?? image }
        // A list of the course's people has short names in their photos: it's the same person.
        var person = writer
        if person == nil, var found = self.person(e) {
            if found.url == nil, let heading { found.name = text(heading) }
            person = found
        }
        let views = text(e.first(".lecturas"))
        let copy = e.twin()
        copy.delete(".pill, .star, a.opcion, .opcion, .download, .tooltip, .lecturas, p.detalle, dl.detalle, form, .hover, .reportar")
        let title = copy.first("h1")
        let emphasis = (title?.all("em") ?? []).map { text($0) }.filter { !$0.isEmpty }
        title?.delete("em")
        let source = heading ?? (Self.stated.contains(module) || module == Self.statistics ? e : nil)
        let target = source?.all("a[href]").first { a in !PageParser.isScript(a) && !["opcion", "star", "download", "hover"].contains(where: a.has) }
        let subtitle = (copy.all("h2") + copy.all("ul.profes li")).map { text($0) }.joinedFilled("\n")
        return Item(
            title: title.map { text($0) } ?? text(copy),
            url: target?.address("href"),
            subtitle: subtitle,
            person: person,
            date: date,
            icon: image,
            pills: (given ?? pills(e)) + emphasis.map { Pill(Self.isNumber($0) ? "💬 " + $0 : $0) } + (views.isEmpty ? [] : [Pill("👁 " + views)]),
            detail: detail,
            download: download,
            star: star,
            links: links + (site.map { [Link($0.after("://").before("/"), $0)] } ?? [])
        )
    }

    // "Contactar" / "Consultar...": opens the mail form with this person or topic filled in.
    private func contact(_ e: Element) -> [Link] {
        e.all("form[id^=correo_]").map { form in
            Link(text(form.first("a")), form.address("action"), post: form.all("input[name]").map { FormValue($0["name"], $0["value"]) })
        }
    }

    private func list(_ e: Element) {
        for li in e.kids {
            if li.tag != "li" {
                block(li)
                continue
            }
            let nested = li.kids.first { $0.tag == "ul" && $0["class"] != "opciones" }
            let a = li.first("a[href]")
            // Semesters: the page comes with one of them open, and each link opens another.
            if let opener = li.kids.first, !li.id().isEmpty, opener.tag == "a", opener["href"].hasPrefix("?id=" + li.id()) {
                let start = blocks.count
                if let nested { list(nested) }
                let rows = blocks[start...].map { block -> Block in
                    guard var item = block.item else { return block }
                    item.isNested = true
                    return .item(item)
                }
                blocks.removeSubrange(start...)
                blocks.append(.fold(Fold(text: text(opener), url: opener.address("href").before("#"), rows: nested == nil ? nil : rows, isOpen: nested != nil)))
            } else if li.first("h1") != nil {
                blocks.append(.item(withByline(li)))
            } else if let nested {
                blocks.append(.heading(li.kids.prefix { $0 !== nested }.map { text($0) }.joined(separator: " ")))
                list(nested)
            } else if module == Self.pages, text(li) != text(li.first("a")) {
                // A sentence with a link in it, not a link.
                blocks.append(.text(html: "• " + rich(li)))
            } else if let a, !PageParser.isScript(a) {
                blocks.append(.item(Item(title: text(a), url: a.address("href"), subtitle: text(li).without(prefix: text(a)).trimmed, icon: li.first("img.icono")?.address("src"))))
            } else if !text(li).isEmpty {
                blocks.append(.text(html: "• " + rich(li)))
            }
        }
    }

    /// A row whose `h2` says who published it: the history, the stars.
    private func withByline(_ e: Element) -> Item {
        let date = text(e.first("h1 em"))
        e.delete("h1 em")
        var item = item(e, date: date)
        if let by = item.person?.name { item.subtitle = item.subtitle.without(prefix: "Por ").without(prefix: by).trimmed.without(prefix: "en ") }
        if item.url == nil, module == "historial", item.icon?.contains("/servicios/notas_") == true { item.url = Grades.address(inHistory: url, named: item.title) }
        if let place = e.first("h2 a[href]:not(.usuario)") { item.links.append(Link(text(place), place.address("href"))) }
        return item
    }

    private func result(_ e: Element) {
        let date = text(e.first("h2 .tiempo_rel"))
        e.delete("h2 .tiempo_rel")
        var item = item(e, writer: person(e), date: date)
        item.subtitle = [text(e.all("h2 a[href]:not(.usuario)").last), text(e.first(".r"))].joinedFilled("\n")
        blocks.append(.item(item))
    }

    private func community(_ e: Element) {
        let facts = e.all("ul.meta li").map { text($0) }.joinedFilled(" · ")
        blocks.append(.item(Item(
            title: text(e.first("h1")), url: e.first("a:has(h1)")?.address("href"),
            subtitle: [text(e.first("h2")), text(e.first(".desc")), facts].joinedFilled("\n"),
            links: e.all(".opciones a.boton[href]").filter { !PageParser.isScript($0) }.map { Link(text($0), $0.address("href"), needsConfirmation: true) }
        )))
    }

    private func album(_ e: Element) {
        let lines = e.textNodes().map { $0.text().trimmed }
        // "En este álbum aparece(n):" and their names.
        let people = e.all("> a.usuario").map { text($0) }.joined(separator: ", ")
        let shown = lines.last { $0.hasSuffix(":") } ?? ""
        blocks.append(.item(Item(
            title: text(e.first("h2")), url: e.first("a[href]")?.address("href"),
            subtitle: [lines.first { $0.contains(where: \.isNumber) } ?? "", people.isEmpty ? "" : "\(shown) \(people)"].joinedFilled("\n"),
            date: text(e.first(".tiempo_rel")), icon: e.first("img")?.address("src")
        )))
    }

    private func photos(_ e: Element) {
        let photos = e.all(".foto").compactMap { f -> Photo? in
            guard let thumbnail = f.first("img")?.address("src") else { return nil }
            return Photo(thumbnail: thumbnail, full: thumbnail.replacingOccurrences(of: "/r/t_", with: "/r/"), caption: text(f))
        }
        if !photos.isEmpty { blocks.append(.photos(photos)) }
    }

    private func poll(_ e: Element) {
        for li in e.all("> li") {
            guard let bar = li.first(".porcentaje") else { return walk(e) }
            let percent = text(bar.first("span"))
            bar.first("span")?.delete()
            let count = text(li.first("em"))
            li.delete("em")
            blocks.append(.bar(Bar(
                label: text(li.kids.first), value: [count, percent].joinedFilled(" · "),
                percent: Double(percent.without(suffix: "%").trimmed.replacingOccurrences(of: ",", with: ".")) ?? 0, tone: PageParser.tone(bar.first(".bar"))
            )))
        }
    }

    // --- Messages ---

    /// The title of a page about one thing.
    private func header(_ e: Element) {
        if text(e.first("h1")).isEmpty, text(e.first("h2")).isEmpty { return }
        let writer = person(e)
        let date = text(e.first(".tiempo_rel"))
        e.delete(".tiempo_rel")
        let item = item(e, writer: writer, date: date)
        var rest = item.subtitle
        if let writer { rest = Self.by.replace(rest.replacingOccurrences(of: writer.name, with: ""), "").trimmed }
        blocks.append(.post(Post(
            id: PageParser.header, title: item.title, person: writer, date: date, html: rest.asHTML, pills: item.pills, star: item.star, links: item.links
        )))
    }

    private func post(_ e: Element) {
        let h2 = e.first("h2")
        let title = e.first("h1 > a[href]:not(.star)")
        let views = text(e.first("span.lecturas"))
        blocks.append(.post(Post(
            id: e["data-id"], title: text(title), url: title?.address("href"), person: person(e), date: text(h2?.first(".tiempo_rel")),
            html: rich(e.first(".msg") ?? e), pills: (h2.map { pills($0) } ?? []) + (views.isEmpty ? [] : [Pill("👁 " + views)]),
            star: star(e), isUnread: e.has("nuevo") || e.has("new")
        )))
    }

    private func thread(_ e: Element) {
        let head = e.first("> .sticky")
        let title = text(e.first("#mensaje-titulo"))
        let id = e.id().without(prefix: "raiz_")
        let messages = e.all("div.msg[id^=mensaje_]")
        // The list shows each conversation as a row; its own page shows them all.
        guard let open = Self.openThread.find(url)?[1] else {
            let counts = e.all("h1 em").map { Pill(($0.has("lecturas") ? "👁 " : "💬 ") + text($0)) }
            blocks.append(.item(Item(
                title: title, url: messages.first?.first("a.permalink")?.address("href"), subtitle: String(text(messages.first?.first(".ta")).prefix(140)),
                person: head.flatMap { person($0) }, date: text(head?.first("h2 .tiempo_rel")), pills: (head.map { pills($0) } ?? []) + counts,
                star: head.flatMap { star($0) }, isUnread: e.has("new")
            )))
            return
        }
        if !messages.contains(where: { $0.id() == "mensaje_" + open }) { return }
        var depths: [String: Int] = [:]
        var authors: [String: Person] = [:]
        conversation = messages.map { m in
            let message = m.id().without(prefix: "mensaje_")
            let isRoot = message == id
            let parent = m.first("ul.menu a[href^=#mensaje_]")?["href"].without(prefix: "#mensaje_") ?? ""
            let depth = isRoot ? 0 : (depths[parent] ?? 0) + 1
            depths[message] = depth
            let byline = isRoot ? head : m.first(".autor")
            var author = byline.flatMap { person($0) }
            authors[message] = author
            if author?.avatar == nil { author?.avatar = m.first(".texto > img.avatar")?.address("src") }
            return Post(
                id: message, title: isRoot ? title : "", person: author, date: text(byline?.first(".tiempo_rel")), html: m.first(".ta").map { rich($0) } ?? "",
                depth: depth, star: byline.flatMap { star($0) }, isUnread: m.has("nuevo") || m.has("connuevo") || (isRoot && e.has("new")),
                canReply: m.first("a[href*=responder]") != nil, answers: depth > 1 ? authors[parent]?.name ?? "" : "",
                isByStarter: !isRoot && author?.url != nil && author?.url == authors[id]?.url
            )
        }
    }

    private func mail(_ e: Element) {
        guard let content = e.first(".texto") else { return }
        let author = e.first(".autor")
        var seen: [Pill] = []
        if let a = e.first("a.lecturas"), !text(a).isEmpty {
            let message = Self.readersOf.find(a["href"])?[1]
            seen = [Pill("👁 " + text(a), people: readers.flatMap { r in message.map { resolve(a, r + $0) } })]
        }
        blocks.append(.post(Post(
            id: e.id(), person: author.map { person($0) ?? Person(text($0.first("h1"))) }, date: text(author?.first("h2")), html: rich(content.first(".ta") ?? content),
            pills: seen, links: e.all("ul.opciones a[href]").filter { !PageParser.isScript($0) && !$0.has("toggleable") }.map { Link(text($0), $0.address("href")) }
        )))
    }

    // --- Forms ---

    private func formElement(_ e: Element) {
        if e["method"].lowercased() == "post" {
            if e.id().hasPrefix("correo_") || roster(e) { return }
            if let table = e.first("table#" + Self.submissionList) {
                let files = e.all("input[type=checkbox]").filter { $0["name"] == "seleccion[]" }
                if !files.isEmpty {
                    actions.append(Link("Descargar (\(files.count))", e.address("action").orNil ?? url,
                        post: (e.all("input[type=hidden][name]") + files).map { FormValue($0["name"], $0["value"]) }, isDownload: true))
                }
                return submissions(table)
            }
            blocks.append(.form(form(e)))
            e.all("a.boton.borrar[href]").forEach(button)
            return
        }
        let radios = e.all("input[type=radio][onclick*=submit]")
        if let select = e.first("select[onchange*=submit]") {
            filter(e, select["name"], select.all("option").map { ($0["value"], text($0), $0.hasAttr("selected")) }, text(e.first("label")))
        } else if let first = radios.first {
            filter(e, first["name"], radios.map { ($0["value"], text($0.parent()), $0.hasAttr("checked")) }, "")
        } else if let search = e.first("input[type=text][name]") {
            blocks.append(.search(Search(hint: search["placeholder"], value: search["value"], url: address(of: e, search["name"], nil), parameter: search["name"])))
        } else { walk(e) }
    }

    /// The attendance to a class, the grades of an evaluation or of the course: a row per person.
    private func roster(_ e: Element) -> Bool {
        // Whoever can still send some of the final grades does it on the site: it asks who they are, and there's no going back.
        if let act = e.first("table#acta"), act.first("input[name]") == nil {
            act.delete(".formula.dialog")
            act.all("a.usuario").forEach { $0.dissolve() }
            rows(act)
            totals(act)
            return true
        }
        guard let table = e.first("table#asistencia, table#notas") else { return false }
        table.delete(".noprint + .only-print")
        let result = RosterReader(e, url, scale).read(table)
        if !result.isComplete || result.entries.isEmpty { return false }
        roster = result.roster
        if result.roster?.states.isEmpty == false { blocks.append(.tally) }
        blocks += result.entries.map(Block.entry)
        totals(table)
        return true
    }

    /// The average, the median... under each column.
    private func totals(_ table: Element) {
        let heads = table.all("> thead > tr").last?.all("> th") ?? []
        for row in table.all("> tfoot > tr") {
            let cells = row.all("> td")
            guard let at = cells.firstIndex(where: { !text($0).isEmpty }) else { continue }
            let values = cells.indices.dropFirst(at + 1).filter { !text(cells[$0]).isEmpty }.map { Cell(text(heads[safe: $0]), text(cells[$0])) }
            if let last = values.last { blocks.append(.item(Item(title: text(cells[at]), value: last, cells: Array(values.dropLast())))) }
        }
    }

    private func filter(_ form: Element, _ name: String, _ options: [(value: String, text: String, isOn: Bool)], _ label: String) {
        let current = options.firstIndex(where: \.isOn) ?? 0
        blocks.append(.filter(label, options.enumerated().map { i, option in
            Tab(label: option.text, url: address(of: form, name, option.value), isSelected: i == current)
        }))
    }

    /// Where a GET form goes with `name` set to `value`, or left out.
    private func address(of form: Element, _ name: String, _ value: String?) -> String {
        let base = (form.address("action").orNil ?? url).before("#").before("?")
        let fields = form.all("input[type=hidden][name]").filter { $0["name"] != name }.map { FormValue($0["name"], $0["value"]) } + (value.map { [FormValue(name, $0)] } ?? [])
        return fields.isEmpty ? base : base + "?" + SiteEncoding.encode(fields)
    }

    private func form(_ e: Element) -> SiteForm { FormReader(e, url).read() }

    // --- Bits ---

    private func text(_ e: Element?) -> String { PageParser.text(e) }
    private func rich(_ e: Element) -> String { PageParser.richHTML(e) }
    private func resolve(_ e: Element, _ href: String) -> String { SiteURL.resolve(e.getBaseUri(), href) }
    private static func isNumber(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy { "0"..."9" ~= $0 } }

    private func person(_ e: Element) -> Person? {
        let a = e.first("a.usuario") ?? e.first("h1 a[href*=/usuario/]")
        let avatar = e.first("img.avatar, img.foto")
        guard let name = text(a).orNil ?? avatar?["alt"].orNil else { return nil }
        return Person(name, avatar: avatar?.address("src").orNil, url: a?.address("href"), role: role(e))
    }

    /// An icon next to the name or, where a conversation starts, only a class around the photo.
    private func role(_ e: Element) -> Role? {
        if let img = e.first("img.cargo[src]") { return Role(name: img["title"], icon: img.address("src")) }
        guard let id = e.first("div.cargo[class*=cargo-]")?.classes.lazy.compactMap({ Self.roleClass.find($0)?[1] }).first else { return nil }
        let icon = "https://static.u-cursos.cl/images/cargos/\(id).svg"
        // The class has no accents; someone else's icon on the page may have the full name.
        let name = e.ownerDocument()?.all("img.cargo[title]").first { $0.address("src") == icon }?["title"]
        return Role(name: name ?? id.replacingOccurrences(of: "_", with: " ").capitalizedFirst, icon: icon)
    }

    private func star(_ e: Element) -> Star? {
        guard let a = e.first("a.star"), let target = PageParser.scriptURL.find(a["href"])?[1] else { return nil }
        return Star(isOn: a.has("on"), url: resolve(a, target))
    }

    private func pills(_ e: Element) -> [Pill] { e.all(".pill").map { Pill(text($0), PageParser.tone($0)) }.filter { !$0.text.isEmpty } }

    // Marks where a chart was once its scripts are gone.
    private static let chart = "sailer-chart"
    private static let comments = "ul#comentarios"
    private static let attendance = "asistencias2"
    private static let grades = "notas"
    private static let acts = "actas"
    // About the site itself: its networks, its history, its terms.
    private static let pages = "paginas"
    private static let statistics = "estadisticas_curso"
    // The id of a table.
    private static let submissionList = "lista_entregas"
    // Lists where each row says how it's going, and until when.
    private static let stated: Set = ["tests", "coevaluaciones"]
    private static let inline: Set = ["a", "b", "i", "em", "strong", "span", "u", "small", "br", "img", "label"]
    private static let headings: Set = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let edgeBreaks = Pattern("^(\\s*<br ?/?>\\s*)+|(\\s*<br ?/?>\\s*)+$")
    private static let numberColumn = Pattern("N[º°o]?", .caseInsensitive)
    private static let emptyID = Pattern("[?&]id=$")
    private static let by = Pattern("^(por|Por)?\\s*(por)?\\s*")
    private static let readersURL = Pattern("function lecturas\\(.*?quickAjax\\(\\s*'([^']+)'\\s*\\+", .dotMatchesLineSeparators)
    private static let readersOf = Pattern("lecturas\\(\\s*(\\d+)")
    private static let roleClass = Pattern("^cargo-([a-z0-9_]+)$")
    // A forum message's own page (`foro/o/<id>` redirects here).
    private static let openThread = Pattern("[?&]id_mensaje=(\\d+)")
    private static let posterList = Pattern("appendAfiches\\(\\s*(\\[.*?\\])\\s*\\);", .dotMatchesLineSeparators)
}
