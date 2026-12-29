import SailerKit
import SwiftUI

extension Color {
    init(_ tint: Tint) { self.init(.sRGB, red: tint.red, green: tint.green, blue: tint.blue, opacity: tint.alpha) }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.of(.ralsei, isDark: true) }

extension EnvironmentValues {
    /// The colours of the theme.
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Gives `content` the colours of the chosen theme.
struct Themed<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = Palette.of(settings.theme, isDark: scheme == .dark)
        content
            .environment(\.palette, palette)
            .environment(\.locale, settings.locale)
            .tint(Color(palette.accentText))
            .foregroundStyle(Color(palette.onSurface))
    }
}

extension View {
    /// The top bar in the theme's colour, over its background.
    func sailerBar(_ palette: Palette) -> some View {
        toolbarBackground(Color(palette.toolbar), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(palette.background).ignoresSafeArea())
    }

    /// At least as large as a finger.
    func tappable() -> some View { frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}

/// A title for a bar, in its colour: with several lines or a menu, the system's own doesn't do.
struct BarTitle: View {
    let title: String
    var subtitle = ""
    var opens = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(title).font(.headline)
                if opens { Image(systemName: "chevron.down").font(.caption2.bold()) }
            }
            if !subtitle.isEmpty { Text(subtitle).font(.caption2).opacity(0.85) }
        }
        .lineLimit(1)
        .foregroundStyle(Color(palette.onToolbar))
        .accessibilityElement(children: .combine)
    }
}

/// The app's main buttons.
struct FilledButton: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Color(isEnabled ? palette.onAccent : palette.onSurfaceMuted))
            .background(Color(isEnabled ? palette.accent : palette.onSurface.opacity(0.1)), in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// One of several to choose from.
struct ChoiceButton: ButtonStyle {
    let isChosen: Bool
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(Color(isChosen ? palette.accentText : palette.onSurface))
            .background(isChosen ? Color(palette.accentText).opacity(0.16) : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(palette.background.mixed(with: palette.onSurface, 0.25))))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A small outlined button inside a page's row.
struct ChipButton: ButtonStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .foregroundStyle(Color(palette.accentText))
            .overlay(Capsule().strokeBorder(Color(palette.divider)))
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// One after the other, going on below when there's no more room.
struct Flow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ views: Subviews, _ width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + lineSpacing, 0) }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            height = max(height, size.height)
        }
        return (frames, CGSize(width: widest, height: y + height))
    }
}

/// What the app says in passing, at the bottom.
struct ToastView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            if let toast = app.toast {
                HStack(spacing: 12) {
                    Text(toast.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    if let action = toast.action {
                        Button(action) {
                            app.toast = nil
                            toast.run?()
                        }
                        .font(.subheadline.bold())
                        .foregroundStyle(Color(palette.background == palette.surface ? palette.accent : palette.accentText))
                        .tappable()
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .foregroundStyle(.white)
                .background(Color(Tint(0x2B2F33)), in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { app.toast = nil }
                .task(id: toast.id) {
                    UIAccessibility.post(notification: .announcement, argument: toast.text)
                    try? await Task.sleep(for: .seconds(toast.action == nil ? 3.5 : 8))
                    if !Task.isCancelled, app.toast == toast { app.toast = nil }
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.toast)
    }
}
