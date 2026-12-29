import Foundation
import SwiftSoup

/// Reads the data of the site's charts (Google Charts and Chart.js) out of the scripts that draw them.
enum ChartReader {
    private static let chart = "sailer-viz"
    private static let counts = "sailer-counts"

    /// Leaves in place of each chart in `body` an element for `isChart`; the
    /// result has what goes there, by its id. Call before scripts are removed.
    static func extract(_ body: Element) -> [String: Block] {
        var found: [String: Block] = [:]
        func put(_ block: Block, _ place: Element) {
            let id = "\(chart)-\(found.count)"
            found[id] = block
            let mark = makeElement("div", class: chart, in: place.getBaseUri())
            mark.set("id", id)
            place.swap(for: mark)
        }
        let scripts = body.all("script").map(\.script)
        func script(of id: String) -> String? { id.isEmpty ? nil : scripts.first { $0.contains("'\(id)'") } }

        // "Por Día", "Por Semana": the same chart several times, all but one hidden.
        let views = body.all("div.g:has(.viz)")
        if let switcher = body.first("ul.filtros:has(input[type=radio][onclick*=.g])"), !views.isEmpty {
            let labels = switcher.all("label").map { PageParser.text($0) }
            let charts = views.enumerated().compactMap { i, view in script(of: view.first(".viz")!.id()).flatMap { bars($0, labels[safe: i] ?? "") } }
            views.forEach { $0.delete() }
            if charts.isEmpty { switcher.delete() } else { put(.charts(charts), switcher) }
        }
        for e in body.all(".viz") {
            // PageReader reads these from the table around them.
            if e.nearest("td[rowspan]") != nil { continue }
            // The section that tells what a class is like.
            if body.has("integrantes") {
                count(e, script(of: e.id()))
                continue
            }
            if let script = script(of: e.id()), let block = pie(script) ?? histogram(script) { put(block, e) }
        }
        for e in body.all(".chart") {
            if let canvas = e.kids.first(where: { $0.tag == "canvas" }), let block = script(of: canvas.id()).flatMap(radar) { put(block, e) }
        }
        return found
    }

    /// What a class is like, whichever way it's drawn: how many people there are of each kind, for `bars`.
    private static func count(_ e: Element, _ script: String?) {
        var totals: [(name: String, count: Double)] = []
        if e.has("viz-dots") {
            // A little person for each student.
            for name in e.all(".viz-dots-element[title]").map({ $0["title"] }) {
                if let i = totals.firstIndex(where: { $0.name == name }) { totals[i].count += 1 } else { totals.append((name, 1)) }
            }
        } else {
            guard let table = script.flatMap(Table.init) else { return }
            totals = table.names.enumerated().map { ($1, table.number($0, 1)) }
        }
        let list = makeElement("div", class: counts)
        for (name, count) in totals {
            guard let i = try? list.appendElement("i") else { continue }
            i.set("title", name)
            i.set("data-count", String(count))
        }
        e.swap(for: list)
    }

    static func isCounts(_ e: Element) -> Bool { e.has(counts) }
    static func isChart(_ e: Element) -> Bool { e.has(chart) }

    /// The bars `count` left in `e`; the longest is the most common.
    static func bars(_ e: Element) -> [Block] {
        let totals = e.kids.map { ($0["title"], Double($0["data-count"]) ?? 0) }
        guard let max = totals.map(\.1).max(), max > 0 else { return [] }
        return totals.map { .bar(Bar(label: $0.0, value: plain($0.1), percent: $0.1 / max * 100, tone: .none)) }
    }

    private struct Table {
        let columns: [String]
        let rows: [[JSON]]
        let colors: [String]

        init?(_ script: String) {
            guard let columns = ChartReader.columns.find(script).flatMap({ JSON($0[1])?.array }), let rows = ChartReader.rows.find(script).flatMap({ JSON($0[1])?.array }) else { return nil }
            self.columns = columns.map { $0.text("label") }
            self.rows = rows.map { $0.array ?? [] }
            colors = ChartReader.colors.find(script).flatMap { JSON($0[1])?.array }?.compactMap(\.string) ?? []
        }

        var names: [String] { rows.map { ($0.first?.string ?? "").trimmed } }
        func number(_ row: Int, _ column: Int) -> Double { rows[row][safe: column]?.double ?? 0 }
        func values(_ column: Int) -> [Double] { rows.indices.map { number($0, column) } }
    }

    private static func pie(_ script: String) -> Block? {
        guard type.find(script)?[1] == "PieChart", let table = Table(script) else { return nil }
        let shares = table.names.enumerated().map { i, name in
            Share(label: name, amount: table.number(i, 1), text: plain(table.number(i, 1)), tone: tone(table.colors[safe: i]))
        }
        return .shares(Shares(label: "", value: plain(shares.map(\.amount).reduce(0, +)), shares: shares, totals: [], notes: []))
    }

    /// The grades of a class, "curso", and the bar with the user's, "estudiante".
    private static func histogram(_ script: String) -> Block? {
        guard type.find(script)?[1] == "BarChart", let table = Table(script), !table.rows.isEmpty, table.columns.count == 3, table.columns[2] == "estudiante" else { return nil }
        return .charts([Chart(label: "", names: table.names, series: [1, 2].map { Series(name: table.columns[$0], values: table.values($0)) }, isHistogram: true)])
    }

    /// Only the first series, the total: what it's made of is in the page's table.
    private static func bars(_ script: String, _ label: String) -> Chart? {
        guard let table = Table(script), !table.rows.isEmpty, table.columns.count > 1 else { return nil }
        return Chart(label: label, names: table.names, series: [Series(name: table.columns[1], values: table.values(1))])
    }

    private static func radar(_ script: String) -> Block? {
        guard let config = chartJS.find(script).flatMap({ JSON($0[1]) }), config.text("type") == "radar",
              let data = config["data"], let names = data["labels"]?.array, let sets = data["datasets"]?.array else { return nil }
        return .charts([Chart(
            label: "", names: names.map { $0.string ?? "" },
            series: sets.map { set in
                Series(name: set.text("label"), values: (set["data"]?.array ?? []).map { $0.double ?? 0 }, tone: tone(set.text("borderColor")))
            },
            isRadar: true, max: config["options"]?["scale"]?["ticks"]?["max"]?.double ?? 0
        )])
    }

    private static func plain(_ number: Double) -> String { number == number.rounded() ? String(Int(number)) : String(number) }

    /// "#92c5de" or "rgba( 43,131,207, 1)", as 0xRRGGBB.
    static func color(_ css: String?) -> Int? {
        guard let css else { return nil }
        if let found = hex.find(css) { return Int(found[1], radix: 16) }
        guard let c = rgb.find(css)?.dropFirst().compactMap({ Int($0) }), c.count == 3 else { return nil }
        return c[0] << 16 | c[1] << 8 | c[2]
    }

    /// What the site means by a color: its greens, yellows, reds and blues change from chart to chart.
    static func tone(_ css: String?) -> Tone {
        guard let color = color(css) else { return .none }
        let (r, g, b) = (color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF)
        let most = max(r, g, b)
        if most - min(r, g, b) < 24 { return .none }
        if most == b { return .info }
        if most == g { return .ok }
        return Double(g) > Double(r) * 0.75 ? .warn : .wrong
    }

    private static let type = Pattern("new google\\.visualization\\.(\\w+Chart)\\(")
    private static let columns = Pattern("cols:\\s*(\\[.*?\\])\\s*\\}", .dotMatchesLineSeparators)
    private static let rows = Pattern("addRows\\(\\s*(\\[.*?\\])\\s*\\)", .dotMatchesLineSeparators)
    private static let colors = Pattern("\"colors\":(\\[[^\\]]*\\])")
    private static let chartJS = Pattern("new Chart\\(\\s*'[^']+',\\s*(\\{.*\\})\\s*\\)", .dotMatchesLineSeparators)
    private static let hex = Pattern("#([0-9a-fA-F]{6})")
    private static let rgb = Pattern("rgba?\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*,\\s*(\\d+)")
}
