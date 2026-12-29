import SailerKit
import SwiftUI

/// The boat of the logo, on its 64x64 canvas.
enum Boat {
    static let mainsail = Path { p in
        p.move(to: CGPoint(x: 34, y: 5))
        p.addCurve(to: CGPoint(x: 51, y: 43), control1: CGPoint(x: 44, y: 16), control2: CGPoint(x: 50, y: 30))
        p.addLine(to: CGPoint(x: 34, y: 43))
        p.closeSubpath()
    }
    static let jib = Path { p in
        p.move(to: CGPoint(x: 30, y: 14))
        p.addCurve(to: CGPoint(x: 14, y: 43), control1: CGPoint(x: 27, y: 24), control2: CGPoint(x: 22, y: 35))
        p.addLine(to: CGPoint(x: 30, y: 43))
        p.closeSubpath()
    }
    static let hull = Path { p in
        p.move(to: CGPoint(x: 7, y: 48))
        p.addLine(to: CGPoint(x: 57, y: 48))
        p.addCurve(to: CGPoint(x: 40, y: 58), control1: CGPoint(x: 54, y: 54), control2: CGPoint(x: 48, y: 58))
        p.addLine(to: CGPoint(x: 20, y: 58))
        p.addCurve(to: CGPoint(x: 7, y: 48), control1: CGPoint(x: 14, y: 58), control2: CGPoint(x: 9, y: 54))
        p.closeSubpath()
    }

    static func draw(_ context: inout GraphicsContext, _ palette: Palette) {
        context.fill(mainsail, with: .color(Color(palette.mainsail)))
        context.fill(jib, with: .color(Color(palette.jib)))
        context.fill(hull, with: .color(Color(palette.hull)))
    }
}

struct BoatView: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 64, y: size.height / 64)
            Boat.draw(&context, palette)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The boat sailing on moving water, under a moon and stars, or a sun in light
/// themes. Change its `scene` in an animation and it sails there.
struct SeaView: View, Animatable {
    /// - water: its height from the bottom
    /// - boatX: 0 is the left edge, 1 the right one
    /// - sky: how far up the moon or sun is: 1 in the sky, 0 gone
    struct Scene: Equatable {
        var water: CGFloat, boatX: CGFloat, boatSize: CGFloat, sky: CGFloat
        static let login = Scene(water: 84, boatX: 0.78, boatSize: 60, sky: 0)

        func at(_ x: CGFloat) -> Scene { Scene(water: water, boatX: x, boatSize: boatSize, sky: sky) }
    }

    /// How far the water has moved, shared by the screens that show the same sea.
    @MainActor final class Clock {
        static let shared = Clock()
        private(set) var phase: CGFloat = 0
        /// How fast the boat is crossing: the water rushes by meanwhile.
        private(set) var surge: CGFloat = 0
        private var last: Date?
        private var boatX: CGFloat = 0

        func tick(_ now: Date, _ boatX: CGFloat, speed: CGFloat) {
            defer { (last, self.boatX) = (now, boatX) }
            guard let last, now > last else { return }
            let time = min(CGFloat(now.timeIntervalSince(last)), 0.05)
            surge += (min(abs(boatX - self.boatX) / time, 1) - surge) * min(time * 6, 1)
            phase += time * (speed + 7 * surge)
        }
    }

    var scene: Scene
    /// 1 is a calm sea.
    var speed: CGFloat = 1
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var isStill

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(scene.water, scene.boatX), .init(scene.boatSize, scene.sky)) }
        set { scene = Scene(water: newValue.first.first, boatX: newValue.first.second, boatSize: newValue.second.first, sky: newValue.second.second) }
    }

    var body: some View {
        TimelineView(.animation(paused: isStill)) { time in
            let clock = Clock.shared
            Canvas { context, size in
                if !isStill { clock.tick(time.date, scene.boatX, speed: speed) }
                draw(&context, size, clock.phase, clock.surge)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The water in front.
    static func water(_ p: Palette) -> Tint { p.background.mixed(with: p.sea, 0.7) }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, _ phase: CGFloat, _ surge: CGFloat) {
        let night = min(max((0.6 - palette.background.luminance) / 0.6, 0), 1)
        let water = size.height - scene.water

        for i in 0..<34 where night > 0 {
            // Scattered, but the same every time.
            let n = CGFloat(i)
            let x = (n * 0.618034 + 0.13).truncatingRemainder(dividingBy: 1) * size.width
            let y = (n * 0.381966 * 1.7 + 0.07).truncatingRemainder(dividingBy: 1) * water * 0.92
            let r = 0.7 + CGFloat(i % 3) * 0.45
            let twinkle = 0.55 + 0.45 * sin(phase * 1.3 + n * 2.1)
            context.fill(circle(x, y, r), with: .color(Color(palette.onSurface.opacity(night * twinkle * 0.5))))
        }
        moon(&context, size, phase, night)
        wave(&context, size, water - 13, 0, phase, palette.background.mixed(with: palette.sea, 0.28))
        wave(&context, size, water - 6, 1, phase, palette.background.mixed(with: palette.sea, 0.48))
        boat(context, size, water, phase, max(min(max((speed - 1) / 4, 0), 1), surge))
        wave(&context, size, water, 2, phase, Self.water(palette))
    }

    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }

    /// A sun in light themes; the shadow that slides over it makes it a crescent moon in dark ones.
    private func moon(_ context: inout GraphicsContext, _ size: CGSize, _ phase: CGFloat, _ night: CGFloat) {
        if scene.sky <= 0 { return }
        let r: CGFloat = 24, x = size.width * 0.86, y = -r * 1.5 + (r * 1.5 + 118) * scene.sky
        let color = palette.accent.mixed(with: palette.onSurface.opacity(1), night * 0.8)
        let glow = r * (2.6 + 0.2 * sin(phase))
        context.fill(circle(x, y, glow), with: .radialGradient(
            Gradient(colors: [Color(color.opacity(0.22)), Color(color.opacity(0))]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: glow
        ))
        let shadow = circle(x - r * (2.1 - 1.6 * night), y - r * 0.25 * night, r)
        context.fill(circle(x, y, r).subtracting(shadow), with: .color(Color(color)))
    }

    private func boat(_ base: GraphicsContext, _ size: CGSize, _ water: CGFloat, _ phase: CGFloat, _ rushing: CGFloat) {
        let side = scene.boatSize, x = scene.boatX * size.width
        if x < -side || x > size.width + side { return }
        let y = water - 3 + swell(x, 1, phase)
        let slope = atan((swell(x + side / 4, 1, phase) - swell(x - side / 4, 1, phase)) / (side / 2)) * 180 / .pi
        for i in 0..<3 {
            let n = CGFloat(i)
            let end = x - side * (0.55 + n * 0.28) + sin(phase * 5 + n) * 3
            base.fill(Path(roundedRect: CGRect(x: end - side * 0.2, y: y - n * 4, width: side * 0.2, height: 2), cornerRadius: 1),
                with: .color(Color(palette.onSurface.opacity(0.35 * rushing * (1 - n * 0.25)))))
        }
        var context = base
        context.translateBy(x: x, y: y)
        context.rotate(by: .degrees(slope + 3 * sin(phase * 1.7) - 9 * rushing))
        context.scaleBy(x: side / 64, y: side / 64)
        context.translateBy(x: -32, y: -53)
        Boat.draw(&context, palette)
    }

    private func wave(_ context: inout GraphicsContext, _ size: CGSize, _ top: CGFloat, _ layer: Int, _ phase: CGFloat, _ color: Tint) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: size.height))
        for x in stride(from: 0, through: size.width + 6, by: 6) { path.addLine(to: CGPoint(x: x, y: top + swell(x, layer, phase))) }
        path.addLine(to: CGPoint(x: size.width + 6, y: size.height))
        path.closeSubpath()
        context.fill(path, with: .color(Color(color)))
    }

    /// How much a wave is above or below its level at `x`. Those closer move faster.
    private func swell(_ x: CGFloat, _ layer: Int, _ phase: CGFloat) -> CGFloat {
        let n = CGFloat(layer), t: CGFloat = phase * (0.8 + 0.45 * n)
        let long: CGFloat = x / (34 - 4 * n) + t + n * 2, short: CGFloat = x / 15 + t * 1.6 + n
        return 4.5 * sin(long) + 1.8 * cos(short)
    }
}

/// While the site is on its way: the boat rocking on two waves.
struct LoadingView: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        VStack(spacing: 24) {
            TimelineView(.animation(paused: isStill)) { time in
                let t = isStill ? 0 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                ZStack(alignment: .bottom) {
                    BoatView().frame(width: 96)
                        .rotationEffect(.degrees(8 * sin(t * 1.9)), anchor: UnitPoint(x: 0.5, y: 0.85))
                        .offset(y: -8 + 4 * sin(t * 2.6))
                    Canvas { context, size in
                        for layer in 0..<2 {
                            var path = Path()
                            let shift: CGFloat = t / 1.2 * 40 * (layer == 0 ? 1 : -1)
                            let level: CGFloat = layer == 0 ? 5 : 10
                            path.move(to: CGPoint(x: 0, y: size.height))
                            for x in stride(from: CGFloat(0), through: size.width, by: 2) {
                                let angle: CGFloat = (x + shift) / 40 * 2 * .pi
                                path.addLine(to: CGPoint(x: x, y: level + 3 * sin(angle)))
                            }
                            path.addLine(to: CGPoint(x: size.width, y: size.height))
                            context.fill(path, with: .color(Color(palette.background.mixed(with: palette.sea, layer == 0 ? 0.45 : 0.75))))
                        }
                    }
                    .frame(width: 160, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(height: 120)
            .accessibilityHidden(true)
            Text(tr("loading_message")).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(palette.background))
    }
}

/// Why there's nothing on screen, and a way to try again.
struct FailureView: View {
    var title = ""
    let message: String
    var retry: (() -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 40)).foregroundStyle(Color(palette.onSurfaceMuted)).accessibilityHidden(true)
            if !title.isEmpty { Text(title).font(.title3.bold()) }
            Text(message).font(.subheadline).foregroundStyle(Color(palette.onSurfaceMuted)).multilineTextAlignment(.center)
            if let retry { Button(tr("action_retry"), action: retry).buttonStyle(ChoiceButton(isChosen: true)).frame(maxWidth: 200).padding(.top, 8) }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
