import SwiftSoup

/// Reads one of the site's forms: a table with a label and its inputs per row.
final class FormReader {
    private let form: Element
    private let url: String
    private var fields: [SiteForm.Field] = []
    private var submits: [SiteForm.Submit] = []
    private var isComplete = true

    init(_ form: Element, _ url: String) {
        self.form = form
        self.url = url
    }

    func read() -> SiteForm {
        rows()
        var hidden: [SiteForm.Field] = []
        for field in fields where field.isHidden && !hidden.contains(field) { hidden.append(field) }
        // The mail form has the same buttons under its text and at the end.
        var buttons: [SiteForm.Submit] = []
        for submit in submits where !buttons.contains(where: { $0.name == submit.name && $0.value == submit.value && $0.group == submit.group }) { buttons.append(submit) }
        return SiteForm(
            action: form.address("action").orNil ?? url, isMultipart: form["enctype"].contains("multipart"),
            fields: hidden + fields.filter { !$0.isHidden }, submits: buttons, isComplete: isComplete && !buttons.isEmpty
        )
    }

    private func text(_ e: Element?) -> String { PageParser.text(e) }

    private func rows() {
        var seen: [Element] = []
        var category = ""
        for row in form.all("tr") {
            if row.ancestors.contains(where: { $0.isIn(seen) }) { continue }
            seen.append(row)
            let group = group(of: row)
            let cells = row.all("> td")
            guard let cell = cells.first else { continue }
            if row.has("separador") {
                let note = text(cell.first("em")).capitalizedFirst
                let copy = cell.twin()
                copy.delete("em")
                fields.append(.section(SiteForm.Section(label: text(copy).orNil ?? note, group: group, note: note)))
                continue
            }
            if cells.count > 1, row.first("> th") == nil {
                // A list with something to choose in each row, under its category.
                let columns = row.nearest("table")?.all("> thead > tr > th") ?? []
                let main = cells.first { $0.first("h1") != nil } ?? cell
                if let at = columns.firstIndex(where: { $0.has("group") }), let group = cells[safe: at], text(group) != category {
                    category = text(group)
                    fields.append(.section(SiteForm.Section(label: category)))
                }
                // Only the last cell is read: anything in the others would be lost when sending.
                if cells.dropLast().contains(where: { $0.first("input, select, textarea") != nil }) { isComplete = false }
                let at = fields.count
                read(cells.last!, text(main.first("h1") ?? main), false, nil)
                if case .choice(var choice)? = fields[safe: at] {
                    choice.note = text(main.first("h2"))
                    fields[at] = .choice(choice)
                }
                continue
            }
            read(cell, text(row.first("> th")), row.has("req") || cell.first("> .req") != nil, group)
        }
        // Whatever is outside the table: hidden inputs, the buttons, a reply's text.
        let rest = form.twin()
        rest.delete("tr")
        read(rest, "", rest.first(".req") != nil, nil)
    }

    // A block that only shows up after pressing something ("Programar Envío").
    private func group(of row: Element) -> String? {
        row.ancestors.prefix { $0 !== form }.first { !$0.id().isEmpty && $0["style"].contains("none") }?.id()
    }

    private func read(_ cell: Element, _ label: String, _ required: Bool, _ group: String?) {
        let start = fields.count
        if cell.all("input.destinatarios, ul.integrantes input[name][type=checkbox]").count > 1 {
            fields.append(.recipients(recipients(cell, label, required, group)))
            return
        }
        var radios: Set<String> = []
        for e in cell.all("input, select, textarea, button") {
            let name = e["name"]
            let type = e["type"]
            let own = nearLabel(e, cell).orNil ?? (fields[start...].contains { !$0.isHidden } ? "" : label)
            if e.tag == "button" || type == "submit" {
                if type.isEmpty || type == "submit" { submits.append(SiteForm.Submit(label: text(e).orNil ?? e["value"], name: name.orNil, value: e["value"], group: group)) }
            } else if e.has("html_select_otro") || e.has("date") {
                // The visible half of a date; the hidden one before it is what's sent.
                continue
            } else if name == "_file2" {
                // Another way to upload files, only used to contact the developers.
                isComplete = false
            } else if name.isEmpty {
                if type == "file" { isComplete = false }
            } else if name == "q" || (e.tag == "select" && e.hasAttr("multiple")) {
                // Looks people up as you type; and lists to pick several from.
                isComplete = false
            } else if type == "hidden", e.has("_upload") {
                fields.append(.file(SiteForm.File(name: name, label: own, isRequired: required, group: group, onlyWith: choice(of: e, cell))))
            } else if type == "hidden", e.parent()?.has("calendario") == true {
                fields.append(.date(SiteForm.Date(name: name, label: own, epochSeconds: Int(e["value"]).flatMap { $0 > 0 ? $0 : nil }, isRequired: required, group: group)))
            } else if type == "hidden" {
                fields.append(.hidden(SiteForm.Hidden(name: name, value: e["value"])))
            } else if e.has("hora") {
                fields.append(.time(SiteForm.Time(name: name, label: own, value: e["value"], isRequired: required, group: group)))
            } else if e.tag == "select" {
                fields.append(.choice(SiteForm.Choice(
                    name: name, label: own, options: e.all("option").map { SiteForm.Option(value: $0["value"], label: text($0)) },
                    selected: (e.first("option[selected]") ?? e.first("option"))?["value"],
                    otherName: cell.all("input.html_select_otro").first { $0["rel"] == name }?["name"], isRequired: required, group: group
                )))
            } else if e.tag == "textarea" {
                fields.append(.text(SiteForm.Text(
                    name: name, label: own, value: e.written, kind: e.has("tinymce") ? .rich : .plain, hint: e["placeholder"], isRequired: required, group: group
                )))
            } else if type == "radio" {
                guard radios.insert(name).inserted else { continue }
                let options = cell.all("input[type=radio]").filter { $0["name"] == name }
                fields.append(.choice(SiteForm.Choice(
                    name: name, label: own == text(e.nearest("label")) ? label : own, options: options.map(option),
                    selected: options.first { $0.hasAttr("checked") }?["value"], isRequired: required, group: group, isOpen: true
                )))
            } else if type == "checkbox" {
                fields.append(.check(SiteForm.Check(
                    name: name, label: text(e.nearest("label")).orNil ?? label, value: e["value"].orNil ?? "on", isChecked: e.hasAttr("checked"),
                    hidesTimes: e["onclick"].contains(".hora"), isRequired: required && e.nearest(".no-req") == nil, group: group
                )))
            } else if ["", "text", "email", "number", "url", "tel", "search"].contains(type) {
                fields.append(.text(SiteForm.Text(
                    name: name, label: own, value: e["value"],
                    kind: e.has("Email") || type == "email" ? .email : type == "number" || e["inputmode"] == "numeric" ? .number : .line,
                    hint: e["placeholder"], maxLength: Int(e["maxlength"]) ?? 0, isRequired: required, group: group
                )))
            } else if !["button", "reset", "image"].contains(type) { isComplete = false }
        }
        // "Intervalo: [date] hasta [date]" reads better as two fields of their own.
        let dates = fields.indices[start...].filter { if case .date = fields[$0] { true } else { false } }
        if dates.count == 2, fields[dates[1]].label == "Hasta", case .date(var from) = fields[dates[0]] {
            from.label = "Desde"
            fields[dates[0]] = .date(from)
        }
        if fields[start...].allSatisfy(\.isHidden), !label.isEmpty, !text(cell).isEmpty { fields.append(.info(info(cell, label, group))) }
        let note = cell.all(".ayuda").map { text($0) }.joined(separator: " ").trimmed
        if note.isEmpty { return }
        for i in fields.indices[start...] {
            if case .text(var field) = fields[i] {
                field.note = note
                fields[i] = .text(field)
                return
            }
            if case .choice(var field) = fields[i] {
                field.note = note
                fields[i] = .choice(field)
                return
            }
        }
    }

    private func info(_ cell: Element, _ label: String, _ group: String?) -> SiteForm.Info {
        let links = cell.all("a.boton[href]").filter { !PageParser.isScript($0) }.map { Link(text($0), $0.address("href")) }
        let image = cell.first("img.foto, img.avatar")?.address("src")
        let rest = cell.twin()
        rest.delete("a.boton, img.foto, img.avatar")
        return SiteForm.Info(label: label, html: text(rest).isEmpty ? "" : PageParser.richHTML(rest), group: group, image: image, links: links)
    }

    /// A radio button's label, second line and the picture it would set.
    private func option(_ radio: Element) -> SiteForm.Option {
        let whole = radio.nearest("label") ?? radio.parent()!
        let script = radio["onclick"]
        let image = Self.image.find(script)?[1]
            ?? Self.copied.find(script).flatMap { found in form.all("[id]").first { $0.id() == found[1] }?.first("img")?.address("src") }
        return SiteForm.Option(value: radio["value"], label: text(whole.first("h1")).orNil ?? text(whole), detail: text(whole.first("h2")), image: image)
    }

    /// The radio button `input` shows up with.
    private func choice(of input: Element, _ cell: Element) -> FormValue? {
        guard let hidden = input.ancestors.prefix(while: { $0 !== cell }).first(where: { $0["style"].contains("none") }),
              let around = hidden.parent(), around !== cell, let radio = around.first("input[type=radio]") else { return nil }
        return FormValue(radio["name"], radio["value"])
    }

    /// The words between an input and the one before it: "hasta".
    private func nearLabel(_ input: Element, _ cell: Element) -> String {
        var node: Node = input
        while let parent = node.parent(), parent !== cell { node = parent }
        var before = node.previousSibling()
        while let it = before {
            if let words = (it as? TextNode)?.text().trimmed, !words.isEmpty { return words.capitalizedFirst }
            if let e = it as? Element, !["br", "i", "style", "script"].contains(e.tag) { return "" }
            before = it.previousSibling()
        }
        return ""
    }

    private func recipients(_ cell: Element, _ label: String, _ required: Bool, _ group: String?) -> SiteForm.Recipients {
        var role = ""
        var people: [SiteForm.Recipient] = []
        for li in cell.all("li") {
            if li.has("sep") {
                role = text(li)
                continue
            }
            guard let box = li.first("input[name][type=checkbox]") else { continue }
            people.append(SiteForm.Recipient(name: box["name"], value: box["value"].orNil ?? "on", label: text(li.first("h1") ?? li), role: role, isChecked: box.hasAttr("checked")))
        }
        return SiteForm.Recipients(name: "", label: label, options: people, isRequired: required, group: group)
    }

    // $('#avatar').html( '<img src=\'...\' />' ) and $('#avatar').html( $('#foto').html() )
    private static let image = Pattern("<img[^>]*src=\\\\?['\"]([^'\"\\\\]+)")
    private static let copied = Pattern("\\$\\('#(\\w+)'\\)\\.html\\(\\)")
}

extension Element {
    /// A textarea's text, with its line breaks.
    var written: String { textNodes().map { $0.getWholeText() }.joined() }
}
