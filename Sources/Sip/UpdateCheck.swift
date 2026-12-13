import AppKit
import Foundation

/// Once a day: an anonymous ping that counts the app's users and asks whether a newer version is out.
/// It sends a random install ID made on first run, the app version, the macOS version and the chip type.
/// Nothing about sips, no name, no account. Off switch: "Daily update check" in the ⋯ menu.
@MainActor
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()

    /// The newer version the site offers, if there is one.
    @Published private(set) var newVersion: String?
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "dailyCheck")
            sipLog.notice("daily update check \(self.enabled ? "on" : "off", privacy: .public)")
            if enabled { checkIfDue() } else { newVersion = nil }
        }
    }

    private let defaults = UserDefaults.standard
    private var endpoint = URL(string: "https://takeasip.pages.dev/api/ping")!
    private var downloadPage = URL(string: "https://takeasip.pages.dev/")!
    private var timer: Timer?
    private var inFlight = false

    private init() {
        enabled = defaults.object(forKey: "dailyCheck") as? Bool ?? true
        if enabled, let latest = defaults.string(forKey: "latestVersion"), Self.isNewer(latest, than: current) {
            newVersion = latest
        }
    }

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    /// Random, made once, kept in this Mac's preferences. Not tied to you or the Mac's hardware.
    private var installID: String {
        if let id = defaults.string(forKey: "installID") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "installID")
        return id
    }

    /// `--ping-url <url>` points the check at a test server; `--check-now` ignores "already checked today".
    func start() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--ping-url"), i + 1 < args.count, let url = URL(string: args[i + 1]) {
            endpoint = url
        }
        if args.contains("--check-now") { defaults.removeObject(forKey: "lastCheckDay") }
        // A little after launch, then every hour; it only sends once per day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.checkIfDue() }
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        t.tolerance = 300
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func openDownloadPage() { NSWorkspace.shared.open(downloadPage) }

    private func checkIfDue() {
        let today = Self.utcDay(Date())   // the server counts days in UTC too
        guard enabled, !inFlight, defaults.string(forKey: "lastCheckDay") != today else { return }
        inFlight = true
        let body: [String: String] = ["id": installID, "v": current, "os": Self.macOSVersion, "arch": Self.arch]
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        Task {
            defer { inFlight = false }
            do {
                let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    sipLog.notice("update check: bad answer")
                    return
                }
                defaults.set(today, forKey: "lastCheckDay")
                if let page = (json["url"] as? String).flatMap(URL.init(string:)), page.scheme == "https" {
                    downloadPage = page
                }
                let latest = json["latest"] as? String ?? current
                defaults.set(latest, forKey: "latestVersion")
                newVersion = Self.isNewer(latest, than: current) ? latest : nil
                sipLog.notice("update check: latest \(latest, privacy: .public), this is \(self.current, privacy: .public)")
            } catch {
                sipLog.notice("update check failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    private static func utcDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static var macOSVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    private static var arch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }
}
