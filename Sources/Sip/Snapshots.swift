import AppKit
import SwiftUI

/// `Sip --snapshots <dir>` renders the panel and animation frames to PNGs and exits.
/// A way to check the drawing without clicking through the menu bar.
@MainActor
enum Snapshots {
    static func runIfAsked() -> Bool {
        let args = CommandLine.arguments
        if args.contains("--presence") {
            print("locked=\(Presence.screenLocked) displayAsleep=\(Presence.displayAsleep) idleSeconds=\(Int(Presence.idleSeconds))")
            return true
        }
        if let i = args.firstIndex(of: "--og"), i + 1 < args.count {
            renderShareImage(to: URL(fileURLWithPath: args[i + 1]))
            return true
        }
        if let i = args.firstIndex(of: "--dmg-art"), i + 1 < args.count {
            renderDMGBackground(to: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return true
        }
        if let i = args.firstIndex(of: "--icon-art"), i + 1 < args.count {
            renderIconArt(to: URL(fileURLWithPath: args[i + 1], isDirectory: true))
            return true
        }
        if args.contains("--self-test") {
            selfTest()
            return true
        }
        guard let i = args.firstIndex(of: "--snapshots"), i + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let start = Date(timeIntervalSinceReferenceDate: 1000)

        // Animation strip: one row per mood, frames across time.
        for mood in [Mood.excited, .happy, .calm, .morning] {
            let times: [Double]
            switch mood {
            case .excited: times = [0.05, 0.25, 0.5, 0.72, 0.8, 0.95, 1.1, 1.3, 1.75, 2.3]
            case .morning: times = [0.1, 0.5, 0.9, 1.3, 1.6, 1.8, 2.0, 2.3, 2.7, 3.5]
            default: times = [0.4, 0.55, 0.7, 0.85, 1.0, 1.15, 1.3, 1.45, 1.6, 1.75]
            }
            let strip = HStack(spacing: 0) {
                ForEach(times, id: \.self) { t in
                    VStack(spacing: 2) {
                        BottleSticker(mood: mood, popStart: start)
                            .frame(at: start.addingTimeInterval(t))
                            .frame(width: 160, height: 196)
                        Text(String(format: "%.2fs", t)).font(.system(size: 10, design: .monospaced))
                    }
                }
            }
            .padding(8)
            .background(Color(white: 0.93))
            save(strip, to: dir.appendingPathComponent("frames-\(mood).png"))
        }

        // Whole panel in each state, light and dark.
        let model = Hydration()
        let states: [(String, Bool, ReminderKind, Bool, Int, Double)] = [
            ("due", true, .regular, false, 3, -10), ("cheer", false, .regular, true, 4, -10),
            ("calm", false, .regular, false, 9, -10), ("morning", true, .morning, false, 0, -2.2),
            ("welcome", false, .regular, false, 0, -10),
        ]
        for (name, due, kind, cheer, sips, popAgo) in states {
            model.preview(due: due, kind: kind, cheering: cheer, canUndo: cheer, sips: sips,
                          lastSipAgo: name == "due" ? 30 * 60 + 20 : name == "calm" ? 23 * 60 : nil,
                          welcoming: name == "welcome")
            model.popStart = Date().addingTimeInterval(popAgo)
            for scheme in [ColorScheme.light, .dark] {
                let panel = PanelView(model: model, onDrank: {}, onLater: {}, onUndo: {}, onQuit: {})
                    .background(scheme == .dark ? Color(white: 0.17) : Color(white: 0.96))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .padding(20)
                    .background(scheme == .dark ? Color(white: 0.05) : Color(white: 0.75))
                    .environment(\.colorScheme, scheme)
                save(panel, to: dir.appendingPathComponent("panel-\(name)-\(scheme == .dark ? "dark" : "light").png"))
            }
        }
        print("Snapshots written to \(dir.path)")
        return true
    }

    /// The disk image window's background, 660x400 points, at 1x and 2x.
    /// The app sits at (170, 200) and the Applications folder at (490, 200); the arrow points between them.
    private static func renderDMGBackground(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ink = Color(hex: 0x1D1D1F)
        let gray = Color(hex: 0x6E6E73)
        let art = ZStack {
            LinearGradient(colors: [Color(hex: 0xF2F9FF), .white], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 6) {
                Text("Take a sip.")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(ink)
                Text("Drag the bottle into your Applications folder.")
                    .font(.system(size: 14))
                    .foregroundStyle(gray)
            }
            .position(x: 330, y: 62)
            // Arrow from the app to Applications.
            Path { p in
                p.move(to: CGPoint(x: 262, y: 200))
                p.addQuadCurve(to: CGPoint(x: 392, y: 200), control: CGPoint(x: 327, y: 176))
            }
            .stroke(Color(hex: 0x0071E3).opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 9]))
            Path { p in
                p.move(to: CGPoint(x: 381, y: 190))
                p.addLine(to: CGPoint(x: 394, y: 200))
                p.addLine(to: CGPoint(x: 380, y: 207))
            }
            .stroke(Color(hex: 0x0071E3).opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            Text("Then open Take a Sip from Applications and look for the bottle in your menu bar.")
                .font(.system(size: 11))
                .foregroundStyle(gray)
                .multilineTextAlignment(.center)
                .frame(width: 440)
                .position(x: 330, y: 352)
        }
        .frame(width: 660, height: 400)
        .environment(\.colorScheme, .light)
        for (scale, name) in [(1.0, "background.png"), (2.0, "background@2x.png")] {
            let r = ImageRenderer(content: art)
            r.scale = scale
            guard let img = r.cgImage else { print("render failed"); continue }
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent(name))
        }
        print("DMG background written to \(dir.path)")
    }

    /// The app icon's pieces: the bottle on a clear 1024 canvas (the .icon's foreground layer),
    /// and a flat 1024 composite on a rounded square for the web page and older macOS.
    private static func renderIconArt(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let bottle = BottleArt(clock: 0.35, tilt: 8, slosh: 0.1, mood: .calm)
            .frame(width: 160, height: 196)
            .rotationEffect(.degrees(-8), anchor: .bottom)
            .scaleEffect(3.8)
            .offset(y: 8)
            .frame(width: 1024, height: 1024)
        let sky = LinearGradient(colors: [Color(hex: 0xF4FBFF), Color(hex: 0xB5E3FF)],
                                 startPoint: .top, endPoint: .bottom)
        let flat = ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous).fill(sky)
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
            bottle.scaleEffect(824.0 / 1024.0)
        }
        .frame(width: 1024, height: 1024)
        // Full-bleed square for iPhone and iPad home screens, which round the corners themselves.
        let touch = ZStack {
            Rectangle().fill(sky)
            bottle.scaleEffect(0.9)
        }
        .frame(width: 1024, height: 1024)
        for (name, view) in [("bottle", AnyView(bottle)), ("icon-flat", AnyView(flat)), ("icon-touch", AnyView(touch))] {
            let r = ImageRenderer(content: view.environment(\.colorScheme, .light))
            r.scale = 1
            guard let img = r.cgImage else { print("render failed: \(name)"); continue }
            try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?
                .write(to: dir.appendingPathComponent("\(name).png"))
        }
        print("Icon art written to \(dir.path)")
    }

    /// The 1200x630 picture that shows when the landing page link is shared.
    private static func renderShareImage(to url: URL) {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let ink = Color(hex: 0x14213D)
        let card = HStack(spacing: 40) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Take a sip!")
                    .font(.system(size: 104, weight: .black, design: .rounded))
                    .foregroundStyle(ink)
                Text("A little water bottle for your\nMac's menu bar.")
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(hex: 0x5A6A85))
                    .lineSpacing(4)
                Text("takeasip.pages.dev")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(hex: 0x1E88E5))
                    .padding(.top, 14)
            }
            BottleSticker(mood: .excited, popStart: start)
                .frame(at: start.addingTimeInterval(1.1))
                .frame(width: 160, height: 196)
                .scaleEffect(2.35)
                .frame(width: 380, height: 470)
        }
        .padding(.horizontal, 80)
        .frame(width: 1200, height: 630)
        .background(
            LinearGradient(colors: [Color(hex: 0xF5FAFF), Color(hex: 0xDDF1FF), Color(hex: 0xFFE9DE)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        guard let image = renderer.cgImage else { print("render failed"); return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
        print("Share image written to \(url.path)")
    }

    /// Checks the day boundary and quiet-hours rules against fixed times.
    private static func selfTest() {
        let cal = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        var failures = 0
        func check(_ name: String, _ got: Bool, _ want: Bool) {
            let ok = got == want
            if !ok { failures += 1 }
            print("\(ok ? "PASS" : "FAIL")  \(name)")
        }
        let k = Hydration.dayKey
        check("1 AM sip counts for the night before", k(at(14, 1)) == "2026-12-13", true)
        check("3:59 AM still the night before", k(at(14, 3, 59)) == "2026-12-13", true)
        check("4:00 AM starts the new day", k(at(14, 4)) == "2026-12-14", true)
        check("11 PM is the same day", k(at(14, 23)) == "2026-12-14", true)

        let q = Hydration.quiet
        // 11 PM - 7 AM, greeted on the 14th at 6:30
        check("11:30 PM quiet", q(at(14, 23, 30), 23, 7, "2026-12-14"), true)
        check("2 AM quiet even though yesterday was greeted", q(at(15, 2), 23, 7, "2026-12-14"), true)
        check("6 AM quiet before today's greeting", q(at(15, 6), 23, 7, "2026-12-14"), true)
        check("6:45 AM not quiet after today's greeting", q(at(15, 6, 45), 23, 7, "2026-12-15"), false)
        check("8 AM never quiet", q(at(15, 8), 23, 7, nil), false)
        // 12 AM - 8 AM
        check("12-8: 2 AM quiet though greeted that 'day'", q(at(15, 2), 0, 8, "2026-12-14"), true)
        check("12-8: 5 AM after greeting not quiet", q(at(15, 5), 0, 8, "2026-12-15"), false)
        check("12-8: 9 AM not quiet", q(at(15, 9), 0, 8, nil), false)
        // Off
        check("off: 2 AM not quiet", q(at(15, 2), 0, 0, nil), false)
        let newer = UpdateCheck.isNewer
        check("update: 1.2 is newer than 1.1", newer("1.2", "1.1"), true)
        check("update: 1.10 is newer than 1.9", newer("1.10", "1.9"), true)
        check("update: 1.2 is not newer than 1.2.0", newer("1.2", "1.2.0"), false)
        check("update: 1.1 is not newer than 1.2", newer("1.1", "1.2"), false)
        let ago = Hydration.agoLabel
        check("timer: 30 s reads just now", ago(30) == "just now", true)
        check("timer: 45 min 20 s reads 45 min ago", ago(45 * 60 + 20) == "45 min ago", true)
        check("timer: 60 min reads 1 h ago", ago(3600) == "1 h ago", true)
        check("timer: 95 min reads 1 h 35 min ago", ago(95 * 60) == "1 h 35 min ago", true)
        print(failures == 0 ? "All passed" : "\(failures) failed")
    }

    private static func save<V: View>(_ view: V, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { print("render failed: \(url.lastPathComponent)"); return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
