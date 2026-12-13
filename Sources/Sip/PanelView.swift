import SwiftUI

struct PanelView: View {
    @ObservedObject var model: Hydration
    @ObservedObject var updates = UpdateCheck.shared
    var onDrank: () -> Void
    var onLater: () -> Void
    var onUndo: () -> Void
    var onQuit: () -> Void

    private var mood: Mood {
        if model.isDue { return model.kind == .morning ? .morning : .excited }
        if model.cheering { return .happy }
        return .calm
    }

    var body: some View {
        VStack(spacing: 0) {
            BottleSticker(mood: mood, popStart: model.popStart)
                .frame(width: 160, height: 196)
                .padding(.top, 14)

            Text(headline)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .padding(.top, 10)
                .contentTransition(.opacity)

            TimelineView(.periodic(from: .now, by: 15)) { _ in
                Text(subline)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)

            DropsRow(count: model.sipsToday, goal: Hydration.goal)
                .padding(.top, 10)

            // Live count-up since the last "I drank". Hidden before the first sip of the day.
            TimelineView(.periodic(from: .now, by: 5)) { context in
                if !model.cheering, let since = model.sinceLastSip(at: context.date) {
                    Label(since, systemImage: "timer")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .padding(.top, 6)
                }
            }

            HStack(spacing: 8) {
                if model.isDue {
                    Button("Later", action: onLater).buttonStyle(PillStyle(primary: false))
                } else if model.canUndo {
                    Button(action: onUndo) {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(PillStyle(primary: false))
                }
                Button(action: onDrank) {
                    Label("I drank", systemImage: "drop.fill")
                }
                .buttonStyle(PillStyle(primary: true))
            }
            .padding(.top, 14)
            .padding(.horizontal, 16)

            if let v = updates.newVersion {
                Button(action: updates.openDownloadPage) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Version \(v) is out")
                        Text("Get it").foregroundStyle(Color(hex: 0x1E88E5))
                    }
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }

            Divider().padding(.top, 14)

            HStack {
                Label("Every \(model.intervalMinutes) min", systemImage: "clock")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Picker("Remind me every", selection: $model.intervalMinutes) {
                        ForEach(Hydration.intervals, id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    .pickerStyle(.inline)
                    Picker("Quiet hours", selection: $model.quietPreset) {
                        ForEach(Hydration.quietPresets.indices, id: \.self) { Text(Hydration.quietPresets[$0].label).tag($0) }
                    }
                    Divider()
                    Toggle("Sound", isOn: $model.soundOn)
                    Toggle("Open at login", isOn: $model.openAtLogin)
                    Toggle("Daily update check", isOn: $updates.enabled)
                    Divider()
                    Button("Quit Take a Sip", action: onQuit)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
        .frame(width: 260)
        .animation(.spring(duration: 0.3), value: mood)
    }

    private var headline: String {
        switch mood {
        case .excited: return "Take a sip!"
        case .morning: return "Good morning!"
        case .happy: return "Nice one!"
        case .calm: return "All good"
        }
    }

    private var subline: String {
        switch mood {
        case .excited: return "Your bottle misses you."
        case .morning: return "Start the day with a glass of water."
        case .happy: return "Next sip in \(model.intervalMinutes) min"
        case .calm:
            if model.isQuiet(Date()) { return "Quiet hours until \(model.quietEndsLabel)" }
            return "Next sip in \(model.minutesLeft) min"
        }
    }
}

/// One drop per sip today, out of the daily goal.
struct DropsRow: View {
    let count: Int
    let goal: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<goal, id: \.self) { i in
                Image(systemName: i < count ? "drop.fill" : "drop")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(i < count ? Color(hex: 0x29B6F6) : Color.secondary.opacity(0.45))
            }
            if count > goal {
                Text("+\(count - goal)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: 0x29B6F6))
            }
        }
    }
}

struct PillStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(primary ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(primary
                               ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x4FC3F7), Color(hex: 0x1E88E5)],
                                                              startPoint: .top, endPoint: .bottom))
                               : AnyShapeStyle(Color.primary.opacity(0.09)))
            )
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
