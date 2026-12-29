import Foundation

/// What a page's list shows of its blocks, as the reader folds, filters and goes on.
public enum PageList {
    /// The blocks with the rows of the open folds after them.
    public static func unfolded(_ blocks: [Block]) -> [Block] {
        blocks.flatMap { block -> [Block] in
            if let fold = block.fold, fold.isOpen { return [block] + (fold.rows ?? []) }
            return [block]
        }
    }

    /// The same blocks, loaded again, with the folds that were open.
    public static func keepingFolds(_ blocks: [Block], from old: [Block]) -> [Block] {
        let folds = Dictionary(old.compactMap(\.fold).map { ($0.url, $0) }) { first, _ in first }
        return blocks.map { block in
            guard var fold = block.fold, let before = folds[fold.url] else { return block }
            fold.rows = fold.rows ?? before.rows
            fold.isOpen = before.isOpen && fold.rows != nil
            return .fold(fold)
        }
    }

    /// What `page`, the one after, adds to `blocks`.
    public static func fresh(_ page: [Block], after blocks: [Block]) -> [Block] {
        var more = page.filter {
            switch $0 {
            case .search, .filter, .empty: false
            default: true
            }
        }
        // It repeats the heading the last one ended in.
        if let heading = blocks.last(where: \.isHeading), more.first == heading { more.removeFirst() }
        let known = Set(blocks)
        return more.filter { $0.item == nil || !known.contains($0) }
    }

    /// The rows that contain every word of `query`, under their headings.
    public static func filtered(_ blocks: [Block], by query: String) -> [Block] {
        let words = query.plain.split(separator: " ")
        func fits(_ texts: [String?]) -> Bool {
            let text = texts.compactMap { $0 }.joined(separator: " ").plain
            return words.allSatisfy { text.contains($0) }
        }
        var result: [Block] = []
        var heading: (block: Block, text: String)?
        for block in blocks {
            let texts: [String?]
            switch block {
            case .heading(let text):
                heading = (block, text)
                continue
            case .fold(var fold):
                let rows = (fold.rows ?? []).filter { row in row.item.map { fits([$0.title, fold.text]) } ?? false }
                if fits([fold.text]) { result.append(block) } else if !rows.isEmpty {
                    fold.rows = rows
                    fold.isOpen = true
                    result.append(.fold(fold))
                }
                continue
            case .item(let it): texts = [it.title, it.subtitle, it.person?.name, it.date] + it.pills.map(\.text) + it.cells.map(\.text)
            case .post(let it): texts = [it.title, it.person?.name, it.html]
            case .switches(let label, _): texts = [label]
            case .entry(let it): texts = [it.person.name, it.detail]
            case .field(let it): texts = [it.label, it.html] + it.people.map(\.name)
            default: continue
            }
            guard fits(texts + [heading?.text]) else { continue }
            if let above = heading, !result.contains(above.block) { result.append(above.block) }
            result.append(block)
        }
        return result
    }

    /// Whether the list is long enough to search in it.
    public static func isLong(_ blocks: [Block]) -> Bool {
        blocks.filter {
            switch $0 {
            case .item, .switches, .fold, .entry: true
            default: false
            }
        }.count >= 12
    }

    /// `blocks` with a name for each that is still theirs when the page is loaded again.
    static func rows(_ blocks: [Block]) -> [(id: String, block: Block)] {
        var seen: [String: Int] = [:]
        return blocks.map { block in
            let name = name(of: block)
            let count = seen[name, default: 0]
            seen[name] = count + 1
            return (count == 0 ? name : "\(name)#\(count)", block)
        }
    }

    private static func name(of block: Block) -> String {
        switch block {
        case .item(let it): "item " + (it.url ?? it.title)
        case .post(let it): "post " + (it.url ?? it.id)
        case .entry(let it): "entry " + it.id
        case .fold(let it): "fold " + it.url
        case .heading(let it): "heading " + it
        case .field(let it): "field " + it.label
        case .question(let it): "question " + it.number
        case .switches(let it, _): "switches " + it
        case .filter(let it, _): "filter " + it
        case .bar(let it): "bar " + it.label
        case .preview(let it): "preview " + it.url
        case .text: "text"
        case .empty: "empty"
        case .doodle: "doodle"
        case .tally: "tally"
        case .grade: "grade"
        case .profile: "profile"
        case .shares: "shares"
        case .charts: "charts"
        case .photos: "photos"
        case .search: "search"
        case .form: "form"
        }
    }
}
