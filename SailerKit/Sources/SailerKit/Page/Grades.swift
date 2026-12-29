import Foundation

/// A grade's own page, which the site doesn't have: its row in the course's
/// grades, together with how the class did.
///
/// The history says that a grade was published, without a link to it. It's
/// looked for by name in the course's grades, and only when opened: loading them
/// may mark the new ones as seen.
public enum Grades {
    private static let mark = "#nota="
    private static let id = Pattern("[?&]id_evaluacion=(\\d+)")
    private static let escapedBreak = Pattern("&lt;br ?/?&gt;")

    /// An address for the grade called `name` in the course whose history is at `history`.
    static func address(inHistory history: String, named name: String) -> String {
        history.before("/historial") + "/notas/" + mark + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
    }

    /// An address for the grade with these `statistics`: the site answers it with all the grades.
    static func address(ofStatistics statistics: String) -> String { statistics.before("#").replacingOccurrences(of: "&_modal=1", with: "") }

    /// The grade that `address` is about, in the `grades` of its course.
    public static func find(_ address: String, in grades: SitePage) -> Item? {
        let items = grades.blocks.compactMap(\.item).filter { $0.grade != nil }
        guard address.contains(mark) else {
            guard let wanted = id.find(address)?[1] else { return nil }
            return items.first { id.find($0.grade!.statistics)?[1] == wanted }
        }
        let name = address.after(mark).removingPercentEncoding ?? ""
        // There can be a "Nota Final" and a "Nota final".
        let exact = items.filter { $0.title == name }
        if exact.count == 1 { return exact[0] }
        let alike = items.filter { $0.title.lowercased() == name.lowercased() }
        return alike.count == 1 ? alike[0] : nil
    }

    /// What to show about `item`: the grade, how the class did in it, what was
    /// said about it, and then how the class did in each question.
    public static func page(_ item: Item, statistics: [Block], statisticsLabel: String, detailLabel: String) -> [Block] {
        var sections: [(heading: Block?, blocks: [Block])] = []
        for block in statistics {
            if block.isHeading { sections.append((block, [])) } else {
                if sections.isEmpty { sections.append((nil, [])) }
                sections[sections.count - 1].blocks.append(block)
            }
        }
        func isChart(_ block: Block) -> Bool { if case .charts = block { true } else { false } }
        func chartsFirst(_ blocks: [Block]) -> [Block] { blocks.filter(isChart) + blocks.filter { !isChart($0) } }

        // The average comes last.
        let whole = sections.last?.blocks ?? []
        let figures = whole.filter { !isChart($0) }
        var result: [Block] = [.grade(Grade(title: item.title, category: item.grade?.category ?? "", date: item.subtitle, value: item.value, cells: item.cells, consult: item.grade?.consult))]
        result += whole.filter(isChart)
        if !figures.isEmpty { result += [.heading(statisticsLabel)] + figures }
        if !item.detail.trimmed.isEmpty {
            // Line breaks in what teachers write come escaped now and then.
            result += [.heading(detailLabel), .text(html: escapedBreak.replace(item.detail, "<br>"))]
        }
        // With a single question, it's the same as the average.
        for section in sections.dropLast() where section.blocks != whole {
            if let heading = section.heading { result.append(heading) }
            result += chartsFirst(section.blocks)
        }
        return result
    }
}
