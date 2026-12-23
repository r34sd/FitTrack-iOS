import ActivityKit
import CoreMotion
import SwiftUI
import WidgetKit

// MARK: - Palette (same as the app's Theme.swift)

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

private enum Ink {
    static let bg = Color(hex: 0x0A0A0E)
    static let card = Color(hex: 0x131318)
    static let raised = Color(hex: 0x1C1C23)
    static let text = Color(hex: 0xF4F4F6)
    static let text2 = Color(hex: 0x9D9DA8)
    static let text3 = Color(hex: 0x62626D)
    static let ember = Color(hex: 0xFF6A45)
    static let aqua = Color(hex: 0x5CD6E8)
    static let gold = Color(hex: 0xE6C07E)
    static let emberGradient = [Color(hex: 0xFF8A4C), Color(hex: 0xFF3D71)]
    static let aquaGradient = [Color(hex: 0x7BE8F2), Color(hex: 0x3B8BFF)]
}

// MARK: - Shared data (identical copy of the app's WidgetSnapshot)

struct WidgetSnapshot: Codable {
    var date: Date
    var minutes: Int
    var goalMinutes: Int
    var calories: Int
    var sessions: Int
    var streak: Int
    var water: Int
    var waterGoal: Int
    var steps: Int?
    var stepGoal: Int
    var distance: Double?
    var useKm: Bool
    var live: LiveInfo? = nil

    static let placeholder = WidgetSnapshot(date: Date(), minutes: 22, goalMinutes: 30, calories: 240, sessions: 1,
                                            streak: 4, water: 5, waterGoal: 8, steps: 6_480, stepGoal: 10_000,
                                            distance: 4_700, useKm: true)

    static func load() -> WidgetSnapshot? {
        var ids = ["group.com.example.FitTrack"]
        let parts = (Bundle.main.bundleIdentifier ?? "").split(separator: ".")
        for n in stride(from: parts.count, through: 3, by: -1) {
            ids.append("group." + parts.prefix(n).joined(separator: "."))
        }
        for id in ids {
            guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id),
                  let data = try? Data(contentsOf: dir.appendingPathComponent("widget.json")),
                  let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { continue }
            return snap
        }
        return nil
    }

    /// Yesterday's numbers shouldn't show today: keep the goals and streak, zero the rest.
    func forToday(_ now: Date = Date()) -> WidgetSnapshot {
        var s = self
        // A session the app hasn't reported on for hours was probably ended by iOS.
        if let l = live, now.timeIntervalSince(date) > 3 * 3600 || now.timeIntervalSince(l.start) > 12 * 3600 {
            s.live = nil
        }
        guard !Calendar.current.isDate(date, inSameDayAs: now) else { return s }
        s.minutes = 0; s.calories = 0; s.sessions = 0; s.water = 0
        s.steps = steps == nil ? nil : 0
        s.distance = distance == nil ? nil : 0
        return s
    }
}

// MARK: - Live session (identical copies of the app's LiveInfo / WorkoutActivityAttributes)

struct LiveInfo: Codable, Equatable {
    var kind: String
    var title: String
    var symbol: String
    var start: Date
    var timerStart: Date
    var pausedElapsed: TimeInterval?
    var distance: Double?
    var steps: Int?
    var detail: String?
    var detailLabel: String?
}

struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var timerStart: Date
        var pausedElapsed: TimeInterval?
        var distance: Double?
        var steps: Int?
        var detail: String?
        var detailLabel: String?
    }

    var kind: String
    var title: String
    var symbol: String
    var useKm: Bool
}

private func clockText(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}

/// Elapsed time that ticks by itself on the widget (or stays frozen while paused).
private struct LiveClock: View {
    let timerStart: Date
    let pausedElapsed: TimeInterval?

    var body: some View {
        if let p = pausedElapsed {
            Text(clockText(p))
        } else {
            Text(timerInterval: timerStart...Date.distantFuture, countsDown: false)
        }
    }
}

// MARK: - Timeline

struct FitEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot
    let hasData: Bool
}

struct FitProvider: TimelineProvider {
    func placeholder(in context: Context) -> FitEntry {
        FitEntry(date: Date(), snap: .placeholder, hasData: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (FitEntry) -> Void) {
        if context.isPreview, WidgetSnapshot.load() == nil {
            completion(placeholder(in: context))
            return
        }
        makeEntry(completion)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FitEntry>) -> Void) {
        makeEntry { entry in
            let cal = Calendar.current
            let next = cal.date(byAdding: .minute, value: entry.snap.live != nil ? 5 : 15, to: Date()) ?? Date()
            // Also roll over cleanly at midnight.
            let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: Date()) ?? Date())
            completion(Timeline(entries: [entry], policy: .after(min(next, midnight.addingTimeInterval(5)))))
        }
    }

    private func makeEntry(_ completion: @escaping (FitEntry) -> Void) {
        let stored = WidgetSnapshot.load()
        var snap = (stored ?? WidgetSnapshot(date: Date(), minutes: 0, goalMinutes: 30, calories: 0, sessions: 0,
                                             streak: 0, water: 0, waterGoal: 8, steps: nil, stepGoal: 10_000,
                                             distance: nil, useKm: true)).forToday()
        // Fresher step count straight from the motion sensors, when allowed.
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .authorized else {
            completion(FitEntry(date: Date(), snap: snap, hasData: stored != nil))
            return
        }
        let pedometer = CMPedometer()
        pedometer.queryPedometerData(from: Calendar.current.startOfDay(for: Date()), to: Date()) { data, _ in
            if let data {
                snap.steps = max(snap.steps ?? 0, data.numberOfSteps.intValue)
                if let d = data.distance?.doubleValue { snap.distance = max(snap.distance ?? 0, d) }
            }
            _ = pedometer
            completion(FitEntry(date: Date(), snap: snap, hasData: stored != nil))
        }
    }
}

// MARK: - Views

private struct Ring: View {
    let progress: Double
    let colors: [Color]
    let lineWidth: CGFloat

    var body: some View {
        let p = min(max(progress, 0), 1)
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(p, 0.001))
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .opacity(p > 0 ? 1 : 0)
        }
        .rotationEffect(.degrees(-90))
        .padding(lineWidth / 2)
    }
}

private func overline(_ text: String, _ color: Color = Ink.text2) -> some View {
    Text(text.uppercased())
        .font(.system(size: 10, weight: .semibold))
        .tracking(1.4)
        .foregroundStyle(color)
        .lineLimit(1)
}

private func distanceText(_ m: Double, km: Bool) -> String {
    km ? (m < 1000 ? "\(Int(m)) m" : String(format: "%.1f km", m / 1000))
       : String(format: "%.1f mi", m / 1609.344)
}

struct FitWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FitEntry

    private var s: WidgetSnapshot { entry.snap }
    private var minuteProgress: Double { Double(s.minutes) / Double(max(s.goalMinutes, 1)) }
    private var stepProgress: Double { Double(s.steps ?? 0) / Double(max(s.stepGoal, 1)) }

    var body: some View {
        if let live = s.live {
            switch family {
            case .systemMedium: liveMedium(live)
            case .accessoryCircular: liveCircular(live)
            case .accessoryRectangular: liveRectangular(live)
            case .accessoryInline: liveInline(live)
            default: liveSmall(live)
            }
        } else {
            switch family {
            case .systemMedium: medium
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .accessoryInline: inline
            default: small
            }
        }
    }

    // MARK: Live session views

    private func liveHeader(_ l: LiveInfo) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(l.pausedElapsed == nil ? Ink.ember : Ink.gold)
                .frame(width: 6, height: 6)
            overline(l.pausedElapsed == nil ? "Live · \(l.kind)" : "Paused", l.pausedElapsed == nil ? Ink.ember : Ink.gold)
            Spacer(minLength: 0)
        }
    }

    private func liveMetrics(_ l: LiveInfo) -> [(String, String)] {
        var out: [(String, String)] = []
        if let d = l.distance, l.kind != "Strength" { out.append((distanceText(d, km: s.useKm), "distance")) }
        if let st = l.steps { out.append((st.formatted(), "steps")) }
        if let detail = l.detail, detail != "–" { out.append((detail, l.detailLabel ?? "")) }
        return out
    }

    private func liveSmall(_ l: LiveInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            liveHeader(l)
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Image(systemName: l.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Ink.ember)
                Text(l.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
            }
            LiveClock(timerStart: l.timerStart, pausedElapsed: l.pausedElapsed)
                .font(.system(size: 32, weight: .light).monospacedDigit())
                .foregroundStyle(Ink.text)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let first = liveMetrics(l).first {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(first.0)
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Ink.aqua)
                    Text(first.1)
                        .font(.system(size: 10))
                        .foregroundStyle(Ink.text2)
                }
            }
        }
    }

    private func liveMedium(_ l: LiveInfo) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                liveHeader(l)
                Spacer(minLength: 0)
                Label(l.title, systemImage: l.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Ink.text)
                    .lineLimit(1)
                LiveClock(timerStart: l.timerStart, pausedElapsed: l.pausedElapsed)
                    .font(.system(size: 40, weight: .light).monospacedDigit())
                    .foregroundStyle(Ink.text)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(liveMetrics(l).prefix(3).enumerated()), id: \.offset) { _, m in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(m.0)
                            .font(.system(size: 18, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Ink.text)
                        Text(m.1.uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(Ink.text2)
                    }
                }
                if liveMetrics(l).isEmpty {
                    stat("flame.fill", Ink.ember, "\(s.minutes)", "min today")
                }
            }
            .frame(width: 110, alignment: .leading)
        }
    }

    private func liveCircular(_ l: LiveInfo) -> some View {
        VStack(spacing: 0) {
            Image(systemName: l.symbol).font(.system(size: 12))
            LiveClock(timerStart: l.timerStart, pausedElapsed: l.pausedElapsed)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
        }
    }

    private func liveRectangular(_ l: LiveInfo) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(l.title, systemImage: l.symbol).font(.headline).widgetAccentable()
            LiveClock(timerStart: l.timerStart, pausedElapsed: l.pausedElapsed)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
            if let first = liveMetrics(l).first {
                Text("\(first.0) \(first.1)").font(.system(size: 13))
            }
        }
    }

    private func liveInline(_ l: LiveInfo) -> some View {
        Label {
            LiveClock(timerStart: l.timerStart, pausedElapsed: l.pausedElapsed)
        } icon: {
            Image(systemName: l.symbol)
        }
    }

    // Small: daily goal ring + steps.
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                overline("Today", Ink.ember)
                Spacer()
                if s.minutes >= s.goalMinutes && s.goalMinutes > 0 {
                    Image(systemName: "trophy.fill").font(.system(size: 11)).foregroundStyle(Ink.gold)
                }
            }
            Spacer(minLength: 4)
            ZStack {
                Ring(progress: minuteProgress, colors: Ink.emberGradient, lineWidth: 9)
                VStack(spacing: -2) {
                    Text("\(s.minutes)")
                        .font(.system(size: 30, weight: .light).monospacedDigit())
                        .foregroundStyle(Ink.text)
                        .minimumScaleFactor(0.6)
                    Text("of \(s.goalMinutes) min")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Ink.text2)
                }
            }
            .frame(width: 88, height: 88)
            .frame(maxWidth: .infinity)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                if let steps = s.steps {
                    Image(systemName: "shoeprints.fill").font(.system(size: 10))
                    Text(steps.formatted()).font(.system(size: 13, weight: .semibold).monospacedDigit())
                    Text("steps").font(.system(size: 10)).foregroundStyle(Ink.text2)
                } else {
                    Image(systemName: "flame.fill").font(.system(size: 10))
                    Text("\(s.calories)").font(.system(size: 13, weight: .semibold).monospacedDigit())
                    Text("kcal").font(.system(size: 10)).foregroundStyle(Ink.text2)
                }
            }
            .foregroundStyle(s.steps != nil ? Ink.aqua : Ink.ember)
            .frame(maxWidth: .infinity)
        }
    }

    // Medium: ring on the left, four stats on the right.
    private var medium: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                overline("Daily goal", Ink.ember)
                ZStack {
                    Ring(progress: minuteProgress, colors: Ink.emberGradient, lineWidth: 11)
                    VStack(spacing: -2) {
                        Text("\(s.minutes)")
                            .font(.system(size: 36, weight: .light).monospacedDigit())
                            .foregroundStyle(Ink.text)
                            .minimumScaleFactor(0.6)
                        Text("of \(s.goalMinutes) min")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Ink.text2)
                    }
                }
                .frame(width: 108, height: 108)
            }

            VStack(alignment: .leading, spacing: 8) {
                if let steps = s.steps {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "shoeprints.fill").font(.system(size: 11)).foregroundStyle(Ink.aqua)
                            Text(steps.formatted())
                                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Ink.text)
                            Text("steps").font(.system(size: 11)).foregroundStyle(Ink.text2)
                            Spacer(minLength: 0)
                            if let d = s.distance {
                                Text(distanceText(d, km: s.useKm))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Ink.text2)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Ink.raised)
                                Capsule()
                                    .fill(LinearGradient(colors: Ink.aquaGradient, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(6, geo.size.width * min(stepProgress, 1)))
                            }
                        }
                        .frame(height: 6)
                    }
                }
                stat("flame.fill", Ink.ember, "\(s.calories)", "kcal")
                stat("drop.fill", Ink.aqua, "\(s.water)/\(s.waterGoal)", "glasses")
                stat("trophy.fill", Ink.gold, "\(s.streak)", s.streak == 1 ? "day streak" : "days streak")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stat(_ symbol: String, _ tint: Color, _ value: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(tint.opacity(0.14), in: Circle())
            Text(value)
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(Ink.text)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(Ink.text2)
                .lineLimit(1)
        }
    }

    // Lock Screen
    private var circular: some View {
        Gauge(value: min(Double(s.minutes), Double(max(s.goalMinutes, 1))), in: 0...Double(max(s.goalMinutes, 1))) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text("\(s.minutes)")
        }
        .gaugeStyle(.accessoryCircular)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("FitTrack").font(.headline).widgetAccentable()
            Label("\(s.minutes) of \(s.goalMinutes) min", systemImage: "flame.fill")
            if let steps = s.steps {
                Label("\(steps.formatted()) steps", systemImage: "shoeprints.fill")
            } else {
                Label("\(s.calories) kcal", systemImage: "bolt.heart.fill")
            }
        }
        .font(.system(size: 13))
    }

    @ViewBuilder
    private var inline: some View {
        if let steps = s.steps {
            Text("\(Image(systemName: "flame.fill")) \(s.minutes) min · \(steps.formatted()) steps")
        } else {
            Text("\(Image(systemName: "flame.fill")) \(s.minutes)/\(s.goalMinutes) min today")
        }
    }
}

// MARK: - Widget

struct FitTrackTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FitTrackToday", provider: FitProvider()) { entry in
            FitWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    ZStack {
                        Ink.bg
                        RadialGradient(colors: [Ink.ember.opacity(0.16), .clear],
                                       center: .top, startRadius: 0, endRadius: 220)
                    }
                }
        }
        .configurationDisplayName("FitTrack Today")
        .description("Your daily goal ring, steps, calories, water and streak.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Live Activity (Lock Screen / Dynamic Island)

private struct ActivityMetric: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Ink.text2)
        }
    }
}

private func activityMetrics(_ a: WorkoutActivityAttributes, _ s: WorkoutActivityAttributes.ContentState) -> [(String, String)] {
    var out: [(String, String)] = []
    if let d = s.distance, a.kind != "Strength" { out.append((distanceText(d, km: a.useKm), "distance")) }
    if let st = s.steps { out.append((st.formatted(), "steps")) }
    if let detail = s.detail, detail != "–" { out.append((detail, s.detailLabel ?? "")) }
    return out
}

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            let a = context.attributes
            let s = context.state
            HStack(spacing: 14) {
                Image(systemName: a.symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(LinearGradient(colors: Ink.emberGradient, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Circle().fill(s.pausedElapsed == nil ? Ink.ember : Ink.gold).frame(width: 6, height: 6)
                        Text(s.pausedElapsed == nil ? "\(a.title.uppercased()) · \(a.kind.uppercased())" : "PAUSED")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.2)
                            .foregroundStyle(s.pausedElapsed == nil ? Ink.ember : Ink.gold)
                            .lineLimit(1)
                    }
                    LiveClock(timerStart: s.timerStart, pausedElapsed: s.pausedElapsed)
                        .font(.system(size: 34, weight: .light).monospacedDigit())
                        .foregroundStyle(Ink.text)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(activityMetrics(a, s).prefix(2).enumerated()), id: \.offset) { _, m in
                        ActivityMetric(value: m.0, label: m.1)
                    }
                }
            }
            .padding(16)
            .activityBackgroundTint(Ink.bg.opacity(0.92))
            .activitySystemActionForegroundColor(Ink.text)
        } dynamicIsland: { context in
            let a = context.attributes
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(a.title, systemImage: a.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Ink.ember)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveClock(timerStart: s.timerStart, pausedElapsed: s.pausedElapsed)
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                        .frame(maxWidth: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 20) {
                        ForEach(Array(activityMetrics(a, s).enumerated()), id: \.offset) { _, m in
                            ActivityMetric(value: m.0, label: m.1)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: a.symbol).foregroundStyle(Ink.ember)
            } compactTrailing: {
                LiveClock(timerStart: s.timerStart, pausedElapsed: s.pausedElapsed)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: a.symbol).foregroundStyle(Ink.ember)
            }
        }
    }
}

@main
struct FitTrackWidgets: WidgetBundle {
    var body: some Widget {
        FitTrackTodayWidget()
        WorkoutLiveActivity()
    }
}
