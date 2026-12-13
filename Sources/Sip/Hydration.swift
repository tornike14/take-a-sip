import CoreGraphics
import Foundation
import os
import ServiceManagement

enum ReminderKind: String { case regular, morning }

/// Reminder events go to the system log, so an early or missing reminder can be checked later:
/// log show --predicate 'subsystem == "com.tornike.sip"' --last 1d
let sipLog = Logger(subsystem: "com.tornike.sip", category: "reminders")

/// The reminder clock, today's count, and whether you're at the Mac.
/// Settings and today's count live in UserDefaults.
@MainActor
final class Hydration: ObservableObject {
    static let goal = 8
    static let intervals = [20, 30, 45, 60, 90]
    /// About 2.2 to 3 liters a day from drinks (National Academies), spread over ~16 waking hours,
    /// is 70 to 95 ml every 30 minutes: a few sips each time. Used until you pick another interval.
    static let defaultInterval = 30
    static let snoozeMinutes = 10
    /// No keyboard or mouse input for this long counts as away.
    static let idleLimit: TimeInterval = 5 * 60
    /// Away at least this long, then back between 4 AM and noon: that's your morning.
    static let morningAway: TimeInterval = 3 * 3600
    static let morningHours = 4..<12
    /// Your day starts at 4 AM, not midnight: a sip at 1 AM still counts for the night before.
    nonisolated static let dayStartHour = 4
    static let undoWindow: TimeInterval = 6
    static let quietPresets: [(label: String, start: Int, end: Int)] = [
        ("Off", 0, 0), ("10 PM – 7 AM", 22, 7), ("11 PM – 7 AM", 23, 7), ("12 AM – 8 AM", 0, 8),
    ]

    @Published private(set) var isDue = false
    @Published private(set) var kind = ReminderKind.regular
    @Published private(set) var cheering = false
    /// The first-launch hello: shown once, until the panel is dismissed.
    @Published private(set) var welcoming = false
    @Published private(set) var canUndo = false
    @Published private(set) var sipsToday = 0
    @Published private(set) var nextDue = Date()
    /// When you last tapped "I drank". Kept across restarts.
    @Published private(set) var lastSip: Date?
    @Published var popStart = Date()

    @Published var intervalMinutes: Int {
        didSet {
            defaults.set(intervalMinutes, forKey: "interval")
            if !isDue { schedule(from: Date()) }
        }
    }
    @Published var soundOn: Bool {
        didSet { defaults.set(soundOn, forKey: "sound") }
    }
    @Published var quietPreset: Int {
        didSet { defaults.set(quietPreset, forKey: "quiet") }
    }
    @Published var openAtLogin: Bool {
        didSet {
            guard openAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if openAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Sip: login item change failed: \(error.localizedDescription)")
            }
            let actual = SMAppService.mainApp.status == .enabled
            if actual != openAtLogin { openAtLogin = actual }
        }
    }

    var onDue: (() -> Void)?

    private struct Away { var since: Date; var hard: Bool }   // hard = locked, display off or asleep
    private struct UndoPoint { var wasDue: Bool; var kind: ReminderKind; var nextDue: Date; var lastSip: Date? }

    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var lastTick = Date()
    private var lastSeenSaved = Date.distantPast
    private var away: Away?
    private var forceMorning = false
    private var lastLogAt: Date?
    private var undoPoint: UndoPoint?
    private var undoTimer: Timer?

    init() {
        let saved = defaults.integer(forKey: "interval")
        let interval = saved > 0 ? saved : Self.defaultInterval
        intervalMinutes = interval
        soundOn = defaults.object(forKey: "sound") as? Bool ?? true
        quietPreset = defaults.object(forKey: "quiet") as? Int ?? 2
        openAtLogin = SMAppService.mainApp.status == .enabled
        nextDue = Date().addingTimeInterval(Double(interval) * 60)
        lastSip = defaults.object(forKey: "lastSip") as? Date
        loadToday()
    }

    // MARK: Clock

    func start(firstReminderIn seconds: TimeInterval? = nil, morningNow: Bool = false) {
        // Starting up after the app was off (restart, login) counts as having been away since we last saw you.
        if let seen = defaults.object(forKey: "lastSeen") as? Date {
            away = Away(since: seen, hard: true)
        }
        if let seconds {
            nextDue = Date().addingTimeInterval(seconds)
            away = nil
        }
        if morningNow {
            forceMorning = true
            away = Away(since: Date(), hard: true)
        }
        Presence.watchLockNotifications()
        lastTick = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = Date()
        let previousTick = lastTick
        lastTick = now
        loadToday()

        // Timers don't run while the Mac sleeps, so a long gap between ticks means it slept.
        if now.timeIntervalSince(previousTick) > 20 {
            if away == nil { away = Away(since: previousTick, hard: true) } else { away?.hard = true }
        }

        let locked = Presence.screenLocked || Presence.displayAsleep
        let idle = Presence.idleSeconds
        if locked || idle >= Self.idleLimit {
            if away == nil {
                away = Away(since: locked ? now : now.addingTimeInterval(-idle), hard: locked)
            } else if locked {
                away?.hard = true
            }
            return   // nobody's here: no panel, no sound
        }

        if let a = away {
            away = nil
            cameBack(after: a, now: now)
        }
        saveLastSeen(now)

        if !isDue && now >= nextDue && !isQuiet(now) {
            fire(.regular)
        }
    }

    private func cameBack(after a: Away, now: Date) {
        let gone = now.timeIntervalSince(a.since)
        sipLog.notice("back after \(Int(gone / 60), privacy: .public) min away (\(a.hard ? "locked or asleep" : "idle", privacy: .public))")
        if shouldGreetMorning(gone: gone, now: now) {
            defaults.set(todayKey, forKey: "morningDay")
            fire(.morning)
            return
        }
        // Back from lock or sleep: start a fresh interval instead of nagging the moment you unlock.
        // Back from just stepping away (idle): an overdue reminder shows now.
        if a.hard && !isDue {
            schedule(from: now)
            sipLog.notice("fresh interval, next reminder at \(self.nextDue.formatted(date: .omitted, time: .standard), privacy: .public)")
        }
    }

    private func shouldGreetMorning(gone: TimeInterval, now: Date) -> Bool {
        if forceMorning { forceMorning = false; return true }
        guard defaults.string(forKey: "morningDay") != todayKey, gone >= Self.morningAway else { return false }
        return Self.morningHours.contains(Calendar.current.component(.hour, from: now))
    }

    /// Quiet hours, except that once you've had your good-morning reminder the day has started.
    func isQuiet(_ date: Date) -> Bool {
        let q = Self.quietPresets[min(quietPreset, Self.quietPresets.count - 1)]
        return Self.quiet(at: date, start: q.start, end: q.end, greetedDay: defaults.string(forKey: "morningDay"))
    }

    nonisolated static func quiet(at date: Date, start: Int, end: Int, greetedDay: String?) -> Bool {
        guard start != end else { return false }
        let h = Calendar.current.component(.hour, from: date)
        let wraps = start > end
        if wraps && h >= start { return true }                         // tonight
        let early = wraps ? h < end : (h >= start && h < end)          // small hours and this morning
        guard early else { return false }
        // The good-morning reminder lifts the rest of the morning's quiet, but never before 4 AM.
        let greeted = greetedDay == dayKey(date) && h >= dayStartHour
        return !greeted
    }

    /// The day a moment belongs to, counted from 4 AM.
    nonisolated static func dayKey(_ date: Date) -> String {
        let shifted = Calendar.current.date(byAdding: .hour, value: -dayStartHour, to: date) ?? date
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: shifted)
    }

    var quietLabel: String { Self.quietPresets[min(quietPreset, Self.quietPresets.count - 1)].label }

    var quietEndsLabel: String {
        let end = Self.quietPresets[min(quietPreset, Self.quietPresets.count - 1)].end
        return end == 0 ? "12 AM" : end < 12 ? "\(end) AM" : end == 12 ? "12 PM" : "\(end - 12) PM"
    }

    private func fire(_ k: ReminderKind) {
        sipLog.notice("reminder fired: \(k.rawValue, privacy: .public), last sip \(self.lastSip?.formatted(date: .omitted, time: .standard) ?? "none", privacy: .public)")
        kind = k
        isDue = true
        cheering = false
        canUndo = false
        onDue?()
    }

    // MARK: Actions

    func drank() {
        let now = Date()
        if let last = lastLogAt, now.timeIntervalSince(last) < 2 { return }   // a double-click counts once
        undoPoint = UndoPoint(wasDue: isDue, kind: kind, nextDue: nextDue, lastSip: lastSip)
        lastLogAt = now
        sipsToday += 1
        lastSip = now
        saveToday()
        isDue = false
        cheering = true
        schedule(from: now)
        sipLog.notice("drank (\(self.sipsToday, privacy: .public) today), next reminder at \(self.nextDue.formatted(date: .omitted, time: .standard), privacy: .public)")

        canUndo = true
        undoTimer?.invalidate()
        let t = Timer(timeInterval: Self.undoWindow, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.canUndo = false }
        }
        RunLoop.main.add(t, forMode: .common)
        undoTimer = t
    }

    /// Takes back the last sip and puts the reminder back the way it was.
    func undo() {
        guard canUndo, let p = undoPoint else { return }
        sipsToday = max(0, sipsToday - 1)
        lastSip = p.lastSip
        saveToday()
        nextDue = p.nextDue
        sipLog.notice("undo, back to \(self.sipsToday, privacy: .public) today")
        kind = p.kind
        isDue = p.wasDue
        cheering = false
        canUndo = false
        undoPoint = nil
        lastLogAt = nil
        undoTimer?.invalidate()
    }

    func later() {
        isDue = false
        cheering = false
        nextDue = Date().addingTimeInterval(Double(Self.snoozeMinutes) * 60)
        sipLog.notice("later, next reminder at \(self.nextDue.formatted(date: .omitted, time: .standard), privacy: .public)")
    }

    func endCheer() { cheering = false }

    /// First launch on this Mac: say hello and turn on Open at login, but only when the app runs from a
    /// real install. Opened straight from the disk image (or a translocated copy), the login item would
    /// point at a path that disappears, so the switch starts off there.
    /// Anyone with saved settings from an earlier version counts as already welcomed.
    func welcomeIfFirstLaunch(force: Bool = false) -> Bool {
        let seen = defaults.bool(forKey: "welcomed") || defaults.object(forKey: "day") != nil
        guard force || !seen else { return false }
        defaults.set(true, forKey: "welcomed")
        let path = Bundle.main.bundlePath
        let installed = !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
        if installed && !openAtLogin { openAtLogin = true }
        sipLog.notice("welcome shown, open at login \(self.openAtLogin ? "on" : "off", privacy: .public)")
        welcoming = true
        return true
    }

    func endWelcome() { welcoming = false }

    var minutesLeft: Int {
        max(0, Int((nextDue.timeIntervalSinceNow / 60).rounded(.up)))
    }

    /// "Last sip 23 min ago", counted from your last "I drank" today. Nil before the first sip of the day.
    func sinceLastSip(at now: Date = Date()) -> String? {
        guard let last = lastSip, sipsToday > 0, Self.dayKey(last) == todayKey else { return nil }
        return "Last sip " + Self.agoLabel(now.timeIntervalSince(last))
    }

    nonisolated static func agoLabel(_ seconds: TimeInterval) -> String {
        let m = max(0, Int(seconds / 60))
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        return m % 60 == 0 ? "\(m / 60) h ago" : "\(m / 60) h \(m % 60) min ago"
    }

    /// For `--snapshots` only: put the model in a given state without waiting.
    func preview(due: Bool, kind: ReminderKind = .regular, cheering: Bool, canUndo: Bool = false, sips: Int,
                 lastSipAgo: TimeInterval? = nil, welcoming: Bool = false) {
        self.welcoming = welcoming
        lastSip = lastSipAgo.map { Date().addingTimeInterval(-$0) }
        isDue = due
        self.kind = kind
        self.cheering = cheering
        self.canUndo = canUndo
        sipsToday = sips
    }

    // MARK: Storage

    private func schedule(from date: Date) {
        nextDue = date.addingTimeInterval(Double(intervalMinutes) * 60)
    }

    private var todayKey: String { Self.dayKey(Date()) }

    private func loadToday() {
        let n = defaults.string(forKey: "day") == todayKey ? defaults.integer(forKey: "sips") : 0
        if n != sipsToday { sipsToday = n }
    }

    private func saveToday() {
        defaults.set(todayKey, forKey: "day")
        defaults.set(sipsToday, forKey: "sips")
        defaults.set(lastSip, forKey: "lastSip")
    }

    private func saveLastSeen(_ now: Date) {
        guard now.timeIntervalSince(lastSeenSaved) >= 60 else { return }
        defaults.set(now, forKey: "lastSeen")
        lastSeenSaved = now
    }
}

/// Is anyone at the Mac? Read fresh every tick.
/// The lock check uses two signals, since neither is documented by Apple: the session's
/// `CGSSessionScreenIsLocked` key, and the system's screenIsLocked / screenIsUnlocked notifications.
@MainActor
enum Presence {
    private static var lockedByNotification = false
    private static var observers: [NSObjectProtocol] = []

    static func watchLockNotifications() {
        guard observers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { lockedByNotification = locked }
            })
        }
    }

    /// Seconds since the last keyboard, mouse or trackpad input. Needs no permission.
    static var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    static var screenLocked: Bool {
        if lockedByNotification { return true }
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    static var displayAsleep: Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }
}
