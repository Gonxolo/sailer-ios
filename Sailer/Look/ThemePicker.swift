import SailerKit
import SwiftUI

/// Swipes through phones that show each theme, with the mode below.
struct ThemePicker: View {
    @Binding var theme: AppTheme
    @Binding var mode: ThemeMode
    @State private var screen = ThemePreview.Screen.forum
    @State private var shown: AppTheme?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { room in
                let width = min((room.size.height - 16) * ThemePreview.size.width / ThemePreview.size.height + 16, room.size.width * 0.8)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(AppTheme.allCases) { it in
                            ThemePreview(theme: it, mode: mode, screen: screen)
                                .padding(8)
                                .frame(width: width, height: room.size.height)
                                .scrollTransition { view, phase in view.scaleEffect(phase.isIdentity ? 1 : 0.86).opacity(phase.isIdentity ? 1 : 0.55) }
                                .onTapGesture { withAnimation { if it == theme { screen = screen.next } else { shown = it } } }
                                .accessibilityElement()
                                .accessibilityLabel(tr("theme_preview", it.title))
                                .accessibilityAddTraits(it == theme ? [.isButton, .isSelected] : .isButton)
                                .id(it)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $shown, anchor: .center)
                .contentMargins(.horizontal, max((room.size.width - width) / 2, 0), for: .scrollContent)
            }
            .frame(minHeight: 160)
            HStack(spacing: 8) {
                ForEach(AppTheme.allCases) { it in
                    Circle().fill(Color(palette.accentText)).frame(width: 8, height: 8).opacity(it == theme ? 1 : 0.3).scaleEffect(it == theme ? 1 : 0.75)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(theme.title).font(.title3.bold())
                Text(theme.about).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted))
                Text(tr("theme_hint")).font(.caption).foregroundStyle(Color(palette.onSurfaceMuted)).padding(.top, 2)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                ForEach(ThemeMode.allCases) { it in
                    Button(it.title) { mode = it }
                        .buttonStyle(ChoiceButton(isChosen: it == mode))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityAddTraits(it == mode ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .onAppear { shown = theme }
        .onChange(of: shown) { _, now in if let now, now != theme { withAnimation { theme = now } } }
    }
}

/// A small phone showing Sailer in a theme, with made-up content.
struct ThemePreview: View {
    enum Screen: CaseIterable {
        case forum, schedule, menu
        var next: Screen { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
    }

    let theme: AppTheme
    let mode: ThemeMode
    let screen: Screen
    @Environment(\.colorScheme) private var scheme
    static let size = CGSize(width: 270, height: 556)

    var body: some View {
        let isDark = mode == .auto ? UIScreen.main.traitCollection.userInterfaceStyle == .dark : mode == .dark
        let palette = Palette.of(theme, isDark: isDark)
        GeometryReader { room in
            let scale = min(room.size.width / Self.size.width, room.size.height / Self.size.height)
            phone(palette)
                .frame(width: Self.size.width, height: Self.size.height)
                .environment(\.dynamicTypeSize, .medium)
                .scaleEffect(scale)
                .frame(width: room.size.width, height: room.size.height)
        }
    }

    private func phone(_ p: Palette) -> some View {
        ZStack(alignment: .topLeading) {
            Color(p.background)
            switch screen {
            case .forum: forum(p).transition(.opacity)
            case .schedule: schedule(p).transition(.opacity)
            case .menu:
                forum(p)
                Color.black.opacity(0.5)
                menu(p).transition(.move(edge: .leading))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .padding(6)
        .background(Color(Tint(0x0B0E10)), in: RoundedRectangle(cornerRadius: 38))
        .overlay(RoundedRectangle(cornerRadius: 38).strokeBorder(Color(Tint(0x5A6268))))
    }

    private func bar(_ p: Palette, _ title: String, _ subtitle: String = "", icon: String) -> some View {
        VStack(spacing: 0) {
            HStack { Text("10:24"); Spacer(); Image(systemName: "battery.75percent") }.font(.system(size: 9, weight: .semibold)).padding(.horizontal, 18).padding(.top, 9)
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 9)) }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
        }
        .foregroundStyle(Color(p.onToolbar))
        .background(Color(p.toolbar))
    }

    private func forum(_ p: Palette) -> some View {
        let colors = EventColors(p, byCourse: true)
        return VStack(alignment: .leading, spacing: 0) {
            bar(p, tr("preview_forum"), Self.courses[0], icon: "line.3.horizontal")
            HStack(spacing: 18) {
                Text(tr("preview_all")).foregroundStyle(Color(p.accentText))
                Text(tr("preview_mine")).foregroundStyle(Color(p.onSurfaceMuted))
            }
            .font(.system(size: 10, weight: .semibold)).padding(.horizontal, 16).frame(height: 30)
            ForEach(Array(Self.posts.enumerated()), id: \.offset) { i, post in
                Color(p.divider).frame(height: 0.7)
                HStack(alignment: .top, spacing: 9) {
                    let avatar = colors.of(kind: post.1)
                    Text(post.1.prefix(1)).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(avatar.text)).frame(width: 26, height: 26).background(Color(avatar.background), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(post.0).font(.system(size: 11, weight: .semibold))
                        Text(post.1).font(.system(size: 8.5)).foregroundStyle(Color(p.onSurfaceMuted))
                        Text(post.2).font(.system(size: 9)).foregroundStyle(Color(p.onSurfaceMuted))
                        Text("\(48 - i * 9)").font(.system(size: 8)).foregroundStyle(Color(p.onSurfaceMuted)).padding(.horizontal, 9).padding(.vertical, 2)
                            .background(Color(p.onSurface.opacity(0.08)), in: Capsule())
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: i == 1 ? "star.fill" : "star").font(.system(size: 11)).foregroundStyle(Color(i == 1 ? p.accentText : p.onSurfaceMuted))
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottomTrailing) {
            Text("+ " + tr("preview_add")).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(p.onAccent)).padding(.horizontal, 16).frame(height: 34)
                .background(Color(p.accent), in: Capsule()).padding(14)
        }
        .foregroundStyle(Color(p.onSurface))
    }

    private func schedule(_ p: Palette) -> some View {
        VStack(spacing: 0) {
            bar(p, tr("calendar_title_personal"), icon: "chevron.left")
            Canvas { context, size in
                let left: CGFloat = 28, top: CGFloat = 40, day = (size.width - left) / 5, hour: CGFloat = 44
                func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ tint: Tint, _ radius: CGFloat = 0) {
                    context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .color(Color(tint)))
                }
                func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ tint: Tint, _ anchor: UnitPoint = .center, isBold: Bool = false) {
                    context.draw(Text(text).font(.system(size: size, weight: isBold ? .semibold : .regular)).foregroundColor(Color(tint)), at: CGPoint(x: x, y: y), anchor: anchor)
                }
                box(left + day * 2, 0, day, size.height, p.accent.opacity(0.12))
                for d in 0..<5 {
                    let x = left + day * (CGFloat(d) + 0.5)
                    if d == 2 { box(x - 11, 9, 22, 22, p.accent, 11) }
                    write("\(21 + d)", x, 20, 11, d == 2 ? p.onAccent : p.onSurface, isBold: true)
                    box(left + day * CGFloat(d), top, 0.6, size.height, p.divider)
                }
                for h in 0..<11 {
                    box(left, top + CGFloat(h) * hour, size.width, 0.6, p.divider)
                    write(String(format: "%02d", 8 + h), 14, top + CGFloat(h) * hour + 6, 8, p.onSurfaceMuted)
                }
                let colors = EventColors(p, byCourse: true)
                for event in Self.events {
                    let c = colors.of(kind: Self.codes[event.0])
                    let x = left + day * CGFloat(event.1) + 1.5, y = top + (event.2 - 8) * hour + 1.5, height = event.3 * hour - 3
                    box(x, y, day - 3, height, c.border, 4)
                    box(x + 0.7, y + 0.7, day - 4.4, height - 1.4, c.background, 3.5)
                    write(Self.codes[event.0], x + 4, y + 9, 8, c.text, .leading, isBold: true)
                    write(event.4, x + 4, y + 20, 8, c.text, .leading)
                }
                box(left, top + 2.4 * hour, size.width, 1.4, p.now)
            }
        }
    }

    private func menu(_ p: Palette) -> some View {
        let colors = EventColors(p, byCourse: true)
        func row(_ label: String, _ icon: Tint, _ tint: Tint) -> some View {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 3).fill(Color(icon)).frame(width: 12, height: 12)
                Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color(tint)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(height: 32)
        }
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("S").font(.system(size: 16, weight: .semibold)).frame(width: 34, height: 34).background(Color(p.onToolbar.opacity(0.25)), in: Circle())
                Text("Sailer").font(.system(size: 13, weight: .semibold))
                Text("u-cursos.cl").font(.system(size: 9))
            }
            .foregroundStyle(Color(p.onToolbar)).padding(14).padding(.top, 14).frame(maxWidth: .infinity, alignment: .leading).background(Color(p.toolbar))
            row(tr("nav_home"), p.onSurfaceMuted, p.onSurface)
            row(tr("nav_schedule"), p.onSurfaceMuted, p.onSurface)
            Color(p.divider).frame(height: 0.7).padding(.vertical, 6)
            ForEach(0..<Self.courses.count, id: \.self) { i in
                row(Self.courses[i], colors.of(kind: Self.codes[i]).text, i == 0 ? p.primary : p.onSurface).background(Color(p.primary.opacity(i == 0 ? 0.18 : 0)))
            }
            Color(p.divider).frame(height: 0.7).padding(.vertical, 6)
            row(tr("nav_settings"), p.onSurfaceMuted, p.onSurface)
            Spacer(minLength: 0)
        }
        .frame(width: 200)
        .background(Color(p.surface))
    }

    // The site's own content, so it isn't translated.
    private static let courses = ["Electromagnetismo", "Cálculo Diferencial", "Álgebra Lineal", "Introducción a la Física Moderna", "Introducción a la Programación"]
    // Codes whose hues are easy to tell apart.
    private static let codes = ["FI1039", "CC1016", "MA1011", "CC1021", "CC1056"]
    private static let posts = [
        ("Dudas para el control", "Antonia Rojas", "¿Entra la materia de la última clase?"),
        ("Fechas de evaluaciones", "Prof. Morales", "Estimadas y estimados, dejo aquí las fechas"),
        ("Apuntes de la clase 7", "Vicente Soto", "Los subí a material docente"),
        ("Grupo de estudio", "Camila Fuentes", "Nos juntamos el jueves en la biblioteca"),
        ("Cambio de sala", "Prof. Morales", "Mañana la clase es en la S19"),
    ]
    // Course, day, start, hours, room.
    private static let events: [(Int, Int, CGFloat, CGFloat, String)] = [
        (1, 0, 8.5, 1.5, "B01"), (1, 2, 8.5, 1.5, "B01"), (2, 1, 10, 1.5, "S19"), (2, 3, 10, 1.5, "S19"), (3, 0, 12, 1.5, "G302"),
        (3, 2, 12, 1.5, "G302"), (4, 1, 14.5, 1.5, "B010"), (4, 4, 14.5, 1.5, "B010"), (0, 4, 8.5, 3, "Q10"), (0, 2, 14.5, 1.5, "Q10"),
    ]
}
