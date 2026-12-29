import SailerKit
import SwiftUI

/// The site's formatted text, with its pictures and formulas.
struct RichTextView: View {
    let html: String
    var size = Font.TextStyle.body
    var isMuted = false
    /// Only the beginning, as in a list of messages.
    var limit: Int?
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        let parts = Self.read(html).parts
        VStack(alignment: .leading, spacing: 8) {
            if let limit {
                Text(html.isEmpty ? "" : Self.read(html).plainText).font(.system(size)).lineLimit(limit)
            } else {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in view(part) }
            }
        }
        .foregroundStyle(Color(isMuted ? palette.onSurfaceMuted : palette.onSurface))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(_ part: RichText.Part) -> some View {
        switch part {
        case .paragraph(let runs): RunsView(runs: runs, size: size)
        case .entry(let runs, let mark, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).font(.system(size)).monospacedDigit()
                RunsView(runs: runs, size: size)
            }
            .padding(.leading, CGFloat(max(depth - 1, 0)) * 20 + 4)
        case .quote(let runs):
            RunsView(runs: runs, size: size).foregroundStyle(Color(palette.onSurfaceMuted)).padding(.leading, 12)
                .overlay(alignment: .leading) { Capsule().fill(Color(palette.divider)).frame(width: 3) }
        case .code(let text):
            ScrollView(.horizontal) { Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).padding(12) }
                .background(Color(palette.onSurface).opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        case .image(let url, let link):
            Button { if let link { app.open(link) } else { app.cover = .image(url, name: "") } } label: { PictureView(url: url) }
                .buttonStyle(.plain).accessibilityLabel(tr("page_photo"))
        }
    }

    // Read once: rows come and go while scrolling.
    private static var kept: [String: RichText] = [:]
    static func read(_ html: String) -> RichText {
        if let text = kept[html] { return text }
        if kept.count > 400 { kept = [:] }
        let text = RichText(html)
        kept[html] = text
        return text
    }
}

/// A picture in a text, no wider than it.
struct PictureView: View {
    let url: String
    @State private var image: UIImage?
    @State private var hasFailed = false
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            if let image = image ?? ImageStore.shared.kept(url, .whole(800)) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: image.size.width, maxHeight: 480)
            } else if hasFailed {
                Image(systemName: "photo").font(.title).foregroundStyle(Color(palette.onSurfaceMuted)).frame(height: 60)
            } else { Color(palette.onSurface).opacity(0.05).frame(height: 160).clipShape(RoundedRectangle(cornerRadius: 8)) }
        }
        .task(id: url) {
            image = await ImageStore.shared.load(url, .whole(800))
            hasFailed = image == nil
        }
    }
}

/// A paragraph: its text and, once they've come, its formulas in the line.
private struct RunsView: View {
    let runs: [RichText.Run]
    let size: Font.TextStyle
    @State private var formulas: [String: UIImage] = [:]
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    private var points: CGFloat { UIFont.preferredFont(forTextStyle: size.uiKit).pointSize }

    var body: some View {
        runs.reduce(Text("")) { $0 + text($1) }
            .font(.system(size))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .task(id: "\(palette.onSurface.hex) \(points) \(runs.hashValue)") {
                for case .formula(let url, _) in runs {
                    if let image = await ImageStore.shared.load(url, .formula(size: points, color: palette.onSurface.hex, width: UIScreen.main.bounds.width - 32)) { formulas[url] = image }
                }
            }
    }

    private func text(_ run: RichText.Run) -> Text {
        switch run {
        case .formula(let url, let alt):
            guard let image = formulas[url] else { return Text(alt).font(.system(size, design: .monospaced)) }
            // In the middle of the line: a formula has no baseline of its own.
            return Text(Image(uiImage: image)).baselineOffset(-(image.size.height - points * 0.7) / 2).accessibilityLabel(alt)
        case .text(let words, let style):
            var part = AttributedString(words)
            if let link = style.link { part.link = SiteURL.url(link); part.foregroundColor = Color(palette.accentText) }
            var text = Text(part)
            if style.isCode || style.scale != 1 { text = text.font(.system(size: points * style.scale, design: style.isCode ? .monospaced : .default)) }
            if style.isBold { text = text.bold() }
            if style.isItalic { text = text.italic() }
            if style.isUnderlined { text = text.underline() }
            if style.isStruck { text = text.strikethrough() }
            return text
        }
    }
}

extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        case .headline: .headline
        default: .body
        }
    }
}
