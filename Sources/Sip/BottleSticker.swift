import SwiftUI

enum Mood: Equatable { case calm, excited, happy, morning }

private let ink = Color(hex: 0x1B2A48)
private let waterTop = Color(hex: 0x4FC3F7)
private let waterDeep = Color(hex: 0x1976D2)
private let waterBack = Color(hex: 0x9BE4FF)
private let capLight = Color(hex: 0xFF8A70)
private let capDark = Color(hex: 0xF4511E)
private let blush = Color(hex: 0xFF8FA3)

/// The cartoon bottle, drawn in code and animated every frame.
/// calm: floats and blinks. excited (a sip is due): hops, squashes, wiggles, splashes drops.
/// happy (just drank): little happy bounces with ^ ^ eyes.
/// morning (first time back after the night): a sun comes up, it stretches and yawns, then wakes up.
struct BottleSticker: View {
    var mood: Mood
    var popStart: Date

    var body: some View {
        TimelineView(.animation) { ctx in
            frame(at: ctx.date)
        }
    }

    /// One frame of the animation. Also used by `--snapshots` to render fixed moments.
    func frame(at date: Date) -> some View {
        let since = date.timeIntervalSince(popStart)
        let clock = date.timeIntervalSinceReferenceDate
        let m = Motion(since: since, clock: clock, mood: mood)

        return GeometryReader { geo in
                let W = geo.size.width, H = geo.size.height
                let bw = W * 0.62, bh = H * 0.78
                ZStack {
                    if mood == .morning {
                        let rise = min(1, max(0, since / 1.1))
                        let eased = 1 - pow(1 - rise, 3)
                        Sun(clock: clock)
                            .position(x: W * 0.8, y: (H - bh) + 18 + (1 - eased) * 46)
                            .opacity(eased)
                    }
                    if mood == .excited {
                        Splash(phase: Motion.excitedPhase(since), W: W, H: H, capTop: H - bh)
                    }
                    BottleArt(clock: clock, tilt: m.waterTilt, slosh: m.slosh, mood: mood, yawning: m.yawning)
                        .frame(width: bw, height: bh)
                        .scaleEffect(x: m.sx, y: m.sy, anchor: .bottom)
                        .rotationEffect(.degrees(m.angle), anchor: UnitPoint(x: 0.5, y: 0.82))
                        .offset(y: m.dy)
                        .position(x: W / 2, y: H - bh / 2 - 4)
                }
                .scaleEffect(Motion.pop(since), anchor: .bottom)
            }
    }
}

/// Where the bottle is at a given moment. Plain math so every frame is deterministic.
struct Motion {
    var angle = 0.0, sx = 1.0, sy = 1.0, dy = 0.0, waterTilt = 0.0, slosh = 0.25
    var yawning = false

    static let cycle = 2.4
    static let morningCycle = 3.6

    /// Seconds into the current hop-squash-wiggle loop. Starts after the pop-in settles.
    static func excitedPhase(_ since: Double) -> Double {
        max(0, since - 0.35).truncatingRemainder(dividingBy: cycle)
    }

    /// Sticker "pop" when the panel appears: a damped spring from 55% to full size.
    static func pop(_ since: Double) -> Double {
        guard since >= 0, since < 1.6 else { return 1 }
        return 1 - 0.45 * exp(-6.5 * since) * cos(15 * since)
    }

    init(since: Double, clock: Double, mood: Mood) {
        switch mood {
        case .calm:
            dy = 3 * sin(clock * 2.0)
            angle = 3 * sin(clock * 1.3)
            slosh = 0.25

        case .happy:
            let p = since.truncatingRemainder(dividingBy: 0.62) / 0.62
            let s = sin(.pi * p)
            dy = -13 * s
            sy = 1 + 0.06 * s
            sx = 1 - 0.04 * s
            angle = 5 * sin(since * 10)
            slosh = 0.7

        case .morning:
            let p = max(0, since - 0.35).truncatingRemainder(dividingBy: Motion.morningCycle)
            yawning = p < 1.3
            slosh = 0.45
            if p < 1.1 {                        // long stretch, eyes shut, big yawn
                let s = sin(.pi / 2 * p / 1.1)
                sy = 1 + 0.11 * s
                sx = 1 - 0.06 * s
                angle = -4 * s
            } else if p < 1.5 {                 // let go, little bounce
                let k = (p - 1.1) / 0.4
                let back = 1 - k, bounce = sin(.pi * k)
                sy = 1 + 0.11 * back - 0.07 * bounce
                sx = 1 - 0.06 * back + 0.06 * bounce
                angle = -4 * back
                slosh = 0.9
            } else {                            // awake: sways and bobs, settling down
                let q = p - 1.5
                let env = max(0, 1 - q / 2.1)
                angle = 6 * sin(q * 4.2) * env
                dy = -4 * abs(sin(q * 4.2)) * env
            }

        case .excited:
            let p = Motion.excitedPhase(since)
            if p < 0.30 {                       // hop up
                let s = sin(.pi * p / 0.30)
                dy = -22 * s
                sy = 1 + 0.08 * s
                sx = 1 - 0.05 * s
                slosh = 0.5
            } else if p < 0.44 {                // land and squash
                let s = sin(.pi * (p - 0.30) / 0.14)
                sy = 1 - 0.14 * s
                sx = 1 + 0.12 * s
                slosh = 0.9
            } else if p < 1.5 {                 // wiggle, dying down
                let k = (p - 0.44) / 1.06
                let env = pow(1 - k, 1.4)
                angle = 16 * sin(k * 2 * .pi * 4.5) * env
                slosh = 0.4 + 0.8 * env
            } else {                            // catch its breath
                dy = -2 * sin((p - 1.5) * 5)
                slosh = 0.35
            }
        }
        waterTilt = -angle * 1.25   // water stays level, with a little overshoot
    }
}

struct BottleArt: View {
    let clock: Double
    let tilt: Double
    let slosh: Double
    let mood: Mood
    var yawning = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let fat = StrokeStyle(lineWidth: 15, lineCap: .round, lineJoin: .round)
            let line = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)

            ZStack {
                // White sticker border with a soft drop shadow.
                ZStack {
                    BottleBody().fill(.white)
                    BottleBody().stroke(.white, style: fat)
                    CapShape().fill(.white)
                    CapShape().stroke(.white, style: fat)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.3), radius: 5, x: 0, y: 3)

                // Glass.
                BottleBody().fill(LinearGradient(colors: [Color(hex: 0xF4FCFF), Color(hex: 0xD6F1FF)],
                                                 startPoint: .top, endPoint: .bottom))

                water(w: w, h: h)

                // Shine.
                Capsule().fill(.white.opacity(0.8))
                    .frame(width: w * 0.07, height: h * 0.2)
                    .position(x: w * 0.21, y: h * 0.42)
                Circle().fill(.white.opacity(0.8))
                    .frame(width: w * 0.07, height: w * 0.07)
                    .position(x: w * 0.21, y: h * 0.57)

                face(w: w, h: h)

                BottleBody().stroke(ink, style: line)

                // Neck ring and cap.
                NeckRing().fill(capDark)
                NeckRing().stroke(ink, style: line)
                CapShape().fill(LinearGradient(colors: [capLight, capDark], startPoint: .top, endPoint: .bottom))
                CapRidges().stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                CapShape().stroke(ink, style: line)
            }
        }
    }

    private func water(w: CGFloat, h: CGFloat) -> some View {
        // The water layer is drawn 1.8x oversized so it still fills the bottle when rotated.
        let surfaceInBottle: CGFloat = 0.46
        let surface = (0.4 + surfaceInBottle) / 1.8
        let amp = h * CGFloat(0.006 + 0.016 * slosh)
        return ZStack {
            WaveShape(surface: surface - 0.008, amp: amp, phase: clock * 2.6 + 1.7, wavelength: w * 0.75)
                .fill(waterBack)
            WaveShape(surface: surface, amp: amp * 0.85, phase: clock * 3.6, wavelength: w * 0.9)
                .fill(LinearGradient(colors: [waterTop, waterDeep], startPoint: .top, endPoint: .bottom))
        }
        .frame(width: w * 1.8, height: h * 1.8)
        .rotationEffect(.degrees(tilt))
        .frame(width: w, height: h)
        .clipShape(BottleBody())
    }

    @ViewBuilder
    private func face(w: CGFloat, h: CGFloat) -> some View {
        let eyeY = h * 0.6
        let blinking = clock.truncatingRemainder(dividingBy: 3.7) < 0.13

        ForEach([0.36, 0.64], id: \.self) { fx in
            Group {
                if yawning {
                    Smile()   // shut, sleepy eyes
                        .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .frame(width: w * 0.12, height: h * 0.025)
                } else if mood == .happy {
                    HappyEye()
                        .stroke(ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .frame(width: w * 0.12, height: h * 0.04)
                } else {
                    ZStack {
                        Ellipse().fill(ink)
                        Circle().fill(.white)
                            .frame(width: w * 0.04, height: w * 0.04)
                            .offset(x: -w * 0.017, y: -h * 0.016)
                    }
                    .frame(width: w * (mood == .excited ? 0.12 : 0.105), height: h * (mood == .excited ? 0.095 : 0.085))
                    .scaleEffect(x: 1, y: blinking ? 0.12 : 1)
                }
            }
            .position(x: w * fx, y: eyeY)
        }

        ForEach([0.24, 0.76], id: \.self) { fx in
            Ellipse().fill(blush.opacity(0.75))
                .frame(width: w * 0.12, height: h * 0.035)
                .position(x: w * fx, y: h * 0.675)
        }

        if yawning {
            ZStack(alignment: .bottom) {
                Ellipse().fill(ink)
                Ellipse().fill(blush)
                    .frame(width: w * 0.07, height: h * 0.025)
            }
            .frame(width: w * 0.11, height: h * 0.075)
            .clipShape(Ellipse())
            .position(x: w * 0.5, y: h * 0.69)
        } else if mood == .calm {
            Smile()
                .stroke(ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: w * 0.13, height: h * 0.025)
                .position(x: w * 0.5, y: h * 0.67)
        } else {
            ZStack(alignment: .bottom) {
                OpenMouth().fill(ink)
                Ellipse().fill(blush)
                    .frame(width: w * 0.09, height: h * 0.03)
                    .offset(y: h * 0.012)
            }
            .frame(width: w * 0.17, height: h * 0.05)
            .clipShape(OpenMouth())
            .position(x: w * 0.5, y: h * 0.675)
        }
    }
}

// MARK: - Drops and sparkles that fly off while it wiggles

struct Splash: View {
    let phase: Double
    let W: CGFloat
    let H: CGFloat
    let capTop: CGFloat

    private let drops: [(dx: CGFloat, dy: CGFloat, size: CGFloat)] = [
        (-1.0, -0.75, 13), (0.2, -1.2, 11), (1.0, -0.7, 14),
    ]

    var body: some View {
        let k = (phase - 0.42) / 0.85
        ZStack {
            if k > 0 && k < 1 {
                ForEach(0..<drops.count, id: \.self) { i in
                    let d = drops[i]
                    let travel = CGFloat(k) * 52
                    DropShape()
                        .fill(LinearGradient(colors: [waterTop, waterDeep], startPoint: .top, endPoint: .bottom))
                        .overlay(DropShape().stroke(.white, lineWidth: 2.5))
                        .frame(width: d.size, height: d.size * 1.35)
                        .rotationEffect(.degrees(Double(d.dx) * 35))
                        .position(x: W / 2 + d.dx * travel,
                                  y: capTop + 8 + d.dy * travel + CGFloat(k * k) * 34)
                        .opacity(1 - k * k)
                }
                ForEach(0..<2, id: \.self) { i in
                    Image(systemName: "sparkle")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color(hex: 0xFFCA28))
                        .shadow(color: .white, radius: 1)
                        .scaleEffect(sin(.pi * k) * 1.1)
                        .position(x: i == 0 ? W * 0.12 : W * 0.88, y: i == 0 ? H * 0.42 : H * 0.3)
                }
            }
        }
    }
}

/// The morning sun behind the bottle, rays turning slowly. Same sticker treatment.
struct Sun: View {
    let clock: Double

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(Color(hex: 0xFFB300))
                    .overlay(Capsule().stroke(.white, lineWidth: 2))
                    .frame(width: 6, height: 13)
                    .offset(y: -31)
                    .rotationEffect(.degrees(Double(i) * 45 + clock * 22))
            }
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xFFE57F), Color(hex: 0xFFB300)],
                                     center: .init(x: 0.4, y: 0.35), startRadius: 2, endRadius: 28))
                .overlay(Circle().stroke(.white, lineWidth: 3.5))
                .frame(width: 44, height: 44)
        }
        .shadow(color: Color(hex: 0xFFB300).opacity(0.45), radius: 8)
    }
}

// MARK: - Shapes (all drawn in the bottle's own box)

struct BottleBody: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        var path = Path()
        path.move(to: p(0.38, 0.12))
        path.addLine(to: p(0.38, 0.19))
        path.addQuadCurve(to: p(0.12, 0.36), control: p(0.12, 0.2))
        path.addLine(to: p(0.12, 0.86))
        path.addQuadCurve(to: p(0.28, 1.0), control: p(0.12, 1.0))
        path.addLine(to: p(0.72, 1.0))
        path.addQuadCurve(to: p(0.88, 0.86), control: p(0.88, 1.0))
        path.addLine(to: p(0.88, 0.36))
        path.addQuadCurve(to: p(0.62, 0.19), control: p(0.88, 0.2))
        path.addLine(to: p(0.62, 0.12))
        path.closeSubpath()
        return path
    }
}

struct CapShape: Shape {
    func path(in r: CGRect) -> Path {
        Path(roundedRect: CGRect(x: r.minX + r.width * 0.31, y: r.minY,
                                 width: r.width * 0.38, height: r.height * 0.125),
             cornerRadius: r.width * 0.06)
    }
}

struct CapRidges: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        let left = r.minX + r.width * 0.31, span = r.width * 0.38
        for i in 1...4 {
            let x = left + span * CGFloat(i) / 5
            path.move(to: CGPoint(x: x, y: r.minY + r.height * 0.03))
            path.addLine(to: CGPoint(x: x, y: r.minY + r.height * 0.095))
        }
        return path
    }
}

struct NeckRing: Shape {
    func path(in r: CGRect) -> Path {
        Path(roundedRect: CGRect(x: r.minX + r.width * 0.34, y: r.minY + r.height * 0.12,
                                 width: r.width * 0.32, height: r.height * 0.04),
             cornerRadius: r.width * 0.02)
    }
}

struct WaveShape: Shape {
    var surface: CGFloat     // fraction of the height, from the top
    var amp: CGFloat
    var phase: Double
    var wavelength: CGFloat

    func path(in r: CGRect) -> Path {
        var path = Path()
        let y0 = r.minY + r.height * surface
        path.move(to: CGPoint(x: r.minX, y: r.maxY))
        var x = r.minX
        while x <= r.maxX + 3 {
            let y = y0 + amp * CGFloat(sin(Double(x / wavelength) * 2 * .pi + phase))
            path.addLine(to: CGPoint(x: x, y: y))
            x += 3
        }
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

struct DropShape: Shape {
    func path(in r: CGRect) -> Path {
        let radius = r.width / 2
        let base = r.maxY - radius
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: base), control: CGPoint(x: r.maxX, y: r.minY + r.height * 0.42))
        path.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: base), control: CGPoint(x: r.minX, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX, y: r.minY + r.height * 0.42))
        path.closeSubpath()
        return path
    }
}

struct Smile: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 2 - r.minY))
        return path
    }
}

struct OpenMouth: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.midX, y: r.minY + r.height * 2))
        path.closeSubpath()
        return path
    }
}

struct HappyEye: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height))
        return path
    }
}
