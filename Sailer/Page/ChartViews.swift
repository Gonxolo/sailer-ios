import SailerKit
import SwiftUI

/// A ring split into parts of a whole, clockwise from the top.
struct RingView: View {
    let shares: [Share]
    @State private var shown = 0.0
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        let total = shares.reduce(0) { $0 + $1.amount }
        let parts = shares.filter { $0.amount > 0 }
        ZStack {
            if total <= 0 { Circle().strokeBorder(Color(palette.divider), lineWidth: 16) } else {
                ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                    let start = parts.prefix(i).reduce(0) { $0 + $1.amount } / total
                    // The background shows between two parts; a single one closes the ring.
                    let gap = parts.count > 1 ? 0.0025 : 0
                    Circle().inset(by: 8)
                        .trim(from: (start + gap) * shown, to: max(start + part.amount / total - gap, start + gap + 0.001) * shown)
                        .stroke(Color(palette.chart(part.tone)), lineWidth: 16)
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .accessibilityHidden(true)
        .onAppear { withAnimation(isStill ? nil : .easeOut(duration: 0.7)) { shown = 1 } }
    }
}

/// How a whole splits up, with its main figure in the middle.
struct SharesView: View {
    let shares: Shares
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 20) {
                ZStack {
                    RingView(shares: shares.shares)
                    VStack(spacing: 0) {
                        Text(shares.value).font(.title.bold()).minimumScaleFactor(0.5).lineLimit(1)
                        Text(shares.label).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)).multilineTextAlignment(.center)
                    }
                    .padding(24)
                }
                .frame(width: 140, height: 140)
                .accessibilityElement(children: .combine)
                VStack(spacing: 0) {
                    ForEach(Array(shares.shares.enumerated()), id: \.offset) { _, it in row(it.label, it.text, dot: palette.chart(it.tone), isMuted: it.amount == 0) }
                    ForEach(Array(shares.totals.enumerated()), id: \.offset) { i, it in
                        if i == 0 { Color(palette.divider).frame(height: 1).padding(.vertical, 4) }
                        row(it.label, it.text)
                    }
                }
            }
            if !shares.notes.isEmpty { Text(shares.notes.joined(separator: "\n")).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)) }
        }
    }

    private func row(_ label: String, _ value: String, dot: Tint? = nil, isMuted: Bool = false) -> some View {
        HStack(spacing: 10) {
            if let dot { Circle().fill(Color(dot)).frame(width: 10, height: 10) }
            Text(label).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).fontWeight(isMuted ? .regular : .bold)
        }
        .font(.subheadline)
        .foregroundStyle(Color(isMuted ? palette.onSurfaceMuted : palette.onSurface))
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The same thing seen in different ways, one at a time.
struct ChartsView: View {
    let charts: [Chart]
    @State private var shown = 0
    @Environment(\.palette) private var palette

    var body: some View {
        if charts.indices.contains(shown) {
            let chart = charts[shown]
            VStack(spacing: 8) {
                if charts.count > 1 {
                    Picker("", selection: $shown) { ForEach(charts.indices, id: \.self) { Text(charts[$0].label).tag($0) } }.pickerStyle(.segmented)
                }
                ChartView(chart: chart, colors: chart.series.map { color($0, chart) }).frame(height: chart.isRadar ? 240 : chart.isHistogram ? 160 : 180)
                Flow(spacing: 16) {
                    ForEach(Array(legend(chart).enumerated()), id: \.offset) { _, it in
                        HStack(spacing: 8) {
                            Circle().fill(Color(it.1)).frame(width: 10, height: 10)
                            Text(it.0).font(.subheadline)
                        }
                    }
                }
            }
        }
    }

    /// The class in the background, the user's bar standing out.
    private func color(_ series: Series, _ chart: Chart) -> Tint {
        if chart.isHistogram && series != chart.series.last { return palette.onSurface.opacity(0.25) }
        return series.tone == .none ? palette.accentText : palette.chart(series.tone)
    }

    private func legend(_ chart: Chart) -> [(String, Tint)] {
        if chart.isHistogram { return chart.series.suffix(1).filter { $0.values.contains { $0 > 0 } }.map { (tr("page_your_grade"), color($0, chart)) } }
        return chart.series.count > 1 ? chart.series.map { ($0.name, color($0, chart)) } : []
    }
}

/// Bars for the first series, all of them as a web, or as a histogram.
struct ChartView: View {
    let chart: Chart
    let colors: [Tint]
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            if chart.isRadar { web(context, size) } else if chart.isHistogram { histogram(context, size) } else { bars(context, size) }
        }
        .accessibilityElement()
        .accessibilityLabel(chart.series.map { series in
            series.name + ": " + zip(chart.names, series.values).filter { $0.1 != 0 }.map { "\($0.0) \(plain($0.1))" }.joined(separator: ", ")
        }.joined(separator: ". "))
    }

    private func plain(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(value) }

    private func label(_ text: String, _ context: GraphicsContext) -> GraphicsContext.ResolvedText {
        context.resolve(Text(text).font(.system(size: 12)).foregroundColor(Color(palette.onSurfaceMuted)))
    }

    private func line(_ context: GraphicsContext, _ from: CGPoint, _ to: CGPoint) {
        context.stroke(Path { $0.move(to: from); $0.addLine(to: to) }, with: .color(Color(palette.divider)), lineWidth: 1)
    }

    private func bars(_ context: GraphicsContext, _ size: CGSize) {
        guard let values = chart.series.first?.values, !values.isEmpty, let color = colors.first else { return }
        let most = max(values.max() ?? 1, 1), left = label(plain(most), context).measure(in: size).width + 8
        let top: CGFloat = 12, bottom = size.height - 22
        for value in [0, most] {
            let y = bottom - (bottom - top) * value / most
            line(context, CGPoint(x: left, y: y), CGPoint(x: size.width, y: y))
            context.draw(label(plain(value), context), at: CGPoint(x: 0, y: y), anchor: .leading)
        }
        let slot = (size.width - left) / CGFloat(values.count)
        // Never so wide that a few of them look like blocks.
        let bar = max(min(slot * 0.7, 40), 1)
        for (i, value) in values.enumerated() where value > 0 {
            let height = (bottom - top) * value / most
            context.fill(Path(roundedRect: CGRect(x: left + slot * (CGFloat(i) + 0.5) - bar / 2, y: bottom - height, width: bar, height: height), cornerRadius: min(2, bar / 4)), with: .color(Color(color)))
        }
        if let first = chart.names.first { context.draw(label(first, context), at: CGPoint(x: left, y: size.height), anchor: .bottomLeading) }
        if chart.names.count > 1, let last = chart.names.last { context.draw(label(last, context), at: CGPoint(x: size.width, y: size.height), anchor: .bottomTrailing) }
    }

    /// Every bar with its name below and how many above, so it needs no axis.
    private func histogram(_ context: GraphicsContext, _ size: CGSize) {
        let totals = chart.names.indices.map { i in chart.series.reduce(0) { $0 + ($1.values.indices.contains(i) ? $1.values[i] : 0) } }
        if totals.isEmpty { return }
        let most = max(totals.max() ?? 1, 1), top: CGFloat = 20, bottom = size.height - 22
        let slot = size.width / CGFloat(totals.count), bar = min(slot * 0.8, 72)
        for (i, total) in totals.enumerated() {
            let x = slot * (CGFloat(i) + 0.5)
            var y = bottom
            for (s, series) in chart.series.enumerated() where series.values.indices.contains(i) {
                let height = (bottom - top) * series.values[i] / most
                context.fill(Path(CGRect(x: x - bar / 2, y: y - height, width: bar, height: height)), with: .color(Color(colors[s])))
                y -= height
            }
            context.draw(label(plain(total), context), at: CGPoint(x: x, y: y - 3), anchor: .bottom)
            context.draw(label(chart.names[i], context), at: CGPoint(x: x, y: size.height), anchor: .bottom)
        }
        line(context, CGPoint(x: 0, y: bottom), CGPoint(x: size.width, y: bottom))
    }

    private func web(_ context: GraphicsContext, _ size: CGSize) {
        let corners = chart.names.count
        if corners < 3 { return }
        let most = chart.max > 0 ? chart.max : max(chart.series.flatMap(\.values).max() ?? 1, 1)
        let center = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(center.x, center.y) - 24
        func point(_ i: Int, _ distance: CGFloat) -> CGPoint {
            let angle = 2 * .pi * CGFloat(i) / CGFloat(corners) - .pi / 2
            return CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
        }
        func trace(_ distance: (Int) -> CGFloat) -> Path {
            Path { path in
                path.addLines((0..<corners).map { point($0, distance($0)) })
                path.closeSubpath()
            }
        }
        for ring in 1...4 { context.stroke(trace { _ in radius * CGFloat(ring) / 4 }, with: .color(Color(palette.divider)), lineWidth: 1) }
        for i in 0..<corners {
            line(context, center, point(i, radius))
            context.draw(label(chart.names[i], context), at: point(i, radius + 12))
        }
        for (s, series) in chart.series.enumerated() {
            let path = trace { radius * min(max((series.values.indices.contains($0) ? series.values[$0] : 0) / most, 0), 1) }
            context.fill(path, with: .color(Color(colors[s]).opacity(0.16)))
            // Thinner on top, so that equal ones still show.
            context.stroke(path, with: .color(Color(colors[s])), lineWidth: CGFloat(2 * (chart.series.count - s)))
        }
    }
}
