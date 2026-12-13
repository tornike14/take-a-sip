import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Hydration()
    private var statusItem: NSStatusItem!
    private var panel: SipPanel!
    private var autoHide: DispatchWorkItem?

    // Menu bar wiggle while a sip is due: a quick shake, then a pause.
    private var wiggleTimer: Timer?
    private var wiggleStep = 0
    private let wiggleAngles: [CGFloat] = [0, 16, -14, 11, -8, 5, -2, 0] + Array(repeating: 0, count: 20)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = StatusIcon.image(angle: 0, due: false)
            button.target = self
            button.action = #selector(iconClicked)
            button.toolTip = "Sip"
        }

        let view = PanelView(
            model: model,
            onDrank: { [weak self] in self?.drank() },
            onLater: { [weak self] in self?.later() },
            onUndo: { [weak self] in self?.undo() },
            onQuit: { NSApp.terminate(nil) },
            onGotIt: { [weak self] in self?.panel.hide() }
        )
        panel = SipPanel(content: view)
        panel.closesOnOutsideClick = { [weak self] in !(self?.model.isDue ?? false) }
        panel.onHide = { [weak self] in
            self?.model.endCheer()
            self?.model.endWelcome()
        }

        model.onDue = { [weak self] in self?.remind() }
        // For trying it out: `--remind-now` shows a reminder right away, `--morning-now` the morning one.
        let args = CommandLine.arguments
        model.start(firstReminderIn: args.contains("--remind-now") ? 1.5 : nil,
                    morningNow: args.contains("--morning-now"))
        UpdateCheck.shared.start()

        // First launch: drop the panel down so people see where the bottle lives. `--welcome-now` forces it.
        if model.welcomeIfFirstLaunch(force: args.contains("--welcome-now")) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.open() }
        }
    }

    @objc private func iconClicked() {
        if panel.isVisible { panel.hide() } else { open() }
    }

    private func open() {
        guard let button = statusItem.button else { return }
        model.popStart = Date()
        panel.show(below: button)
    }

    private func remind() {
        autoHide?.cancel()
        startWiggle()
        if model.soundOn { NSSound(named: "Bottle")?.play() }
        open()
    }

    private func drank() {
        let before = model.sipsToday
        model.drank()
        guard model.sipsToday != before else { return }   // ignored double-click
        stopWiggle()
        model.popStart = Date()
        // Stay up long enough to hit Undo, then get out of the way.
        autoHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.isDue else { return }
            self.panel.hide()
        }
        autoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Hydration.undoWindow, execute: work)
    }

    private func undo() {
        model.undo()
        autoHide?.cancel()
        model.popStart = Date()
        if model.isDue { startWiggle() }
    }

    private func later() {
        autoHide?.cancel()
        model.later()
        stopWiggle()
        panel.hide()
    }

    private func startWiggle() {
        wiggleTimer?.invalidate()
        wiggleStep = 0
        let t = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let angle = self.wiggleAngles[self.wiggleStep % self.wiggleAngles.count]
                self.statusItem.button?.image = StatusIcon.image(angle: angle, due: true)
                self.wiggleStep += 1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        wiggleTimer = t
    }

    private func stopWiggle() {
        wiggleTimer?.invalidate()
        wiggleTimer = nil
        statusItem.button?.image = StatusIcon.image(angle: 0, due: false)
    }
}

/// The menu bar icon: an SF Symbols water bottle, drawn rotated for the wiggle.
@MainActor
enum StatusIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(angle: CGFloat, due: Bool) -> NSImage {
        let key = "\(angle)-\(due)"
        if let hit = cache[key] { return hit }

        var config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if due { config = config.applying(.init(paletteColors: [NSColor(red: 0.16, green: 0.71, blue: 0.96, alpha: 1)])) }
        let name = due ? "waterbottle.fill" : "waterbottle"
        let symbol = (NSImage(systemSymbolName: name, accessibilityDescription: "Sip")
            ?? NSImage(systemSymbolName: "drop.fill", accessibilityDescription: "Sip")!)
            .withSymbolConfiguration(config)!

        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: false) { rect in
            // Rotate around the bottle's base so it rocks like it's standing on the bar.
            let pivot = NSPoint(x: rect.midX, y: rect.minY + 3)
            let t = NSAffineTransform()
            t.translateX(by: pivot.x, yBy: pivot.y)
            t.rotate(byDegrees: -angle)
            t.translateX(by: -pivot.x, yBy: -pivot.y)
            t.concat()
            let s = symbol.size
            symbol.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2,
                                   width: s.width, height: s.height))
            return true
        }
        image.isTemplate = !due
        cache[key] = image
        return image
    }
}
