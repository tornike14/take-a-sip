import AppKit

MainActor.assumeIsolated {
    if Snapshots.runIfAsked() { exit(0) }

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
    app.run()
}
