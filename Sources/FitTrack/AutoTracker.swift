import Combine
import CoreMotion
import SwiftUI

/// Automatic tracking:
///  • logs walks, runs, hikes and rides found in the motion coprocessor's activity history (last 7 days),
///  • starts GPS tracking when you start moving with FitTrack open,
///  • auto-pauses a GPS session while you stand still.
@MainActor
final class AutoTracker: ObservableObject {
    @Published var importEnabled: Bool { didSet { defaults.set(importEnabled, forKey: "autoImport") } }
    @Published var autoStart: Bool { didSet { defaults.set(autoStart, forKey: "autoStartGPS") } }
    @Published var autoPause: Bool { didSet { defaults.set(autoPause, forKey: "autoPauseGPS") } }
    @Published private(set) var lastImportCount: Int?

    private let defaults = UserDefaults.standard
    private let activityManager = CMMotionActivityManager()
    private let pedometer = CMPedometer()
    private var importing = false
    private var watcher: AnyCancellable?

    // Live auto-start / auto-pause state.
    private var movingKind: ActivityType?
    private var movingSince: Date?
    private var stillSince: Date?

    init() {
        let d = UserDefaults.standard
        importEnabled = d.object(forKey: "autoImport") as? Bool ?? true
        autoStart = d.object(forKey: "autoStartGPS") as? Bool ?? true
        autoPause = d.object(forKey: "autoPauseGPS") as? Bool ?? true
    }

    private var lastChecked: Date? {
        get { defaults.object(forKey: "autoImportChecked") as? Date }
        set { defaults.set(newValue, forKey: "autoImportChecked") }
    }

    static var isAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }

    // MARK: History import

    /// Looks through the motion history and logs any untracked walks, runs, hikes and rides.
    func importHistory(into store: WorkoutStore) async {
        guard importEnabled, !importing, Self.isAvailable,
              CMMotionActivityManager.authorizationStatus() == .authorized else { return }
        importing = true
        defer { importing = false }

        let now = Date()
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let from = max(lastChecked ?? weekAgo, weekAgo)
        // Leave the last 10 minutes alone: you may still be moving.
        let to = now.addingTimeInterval(-10 * 60)
        guard to > from else { return }

        let activities: [CMMotionActivity] = await withCheckedContinuation { cont in
            activityManager.queryActivityStarting(from: from, to: to, to: .main) { acts, _ in
                cont.resume(returning: acts ?? [])
            }
        }
        let segments = Self.segments(from: activities, until: to)
        var added = 0
        for seg in segments {
            // Skip anything that overlaps a session you already have.
            if store.workouts.contains(where: { w in
                let wEnd = w.end ?? w.start.addingTimeInterval(Double(w.activeMinutes) * 60)
                return w.start < seg.end && wEnd > seg.start
            }) { continue }

            let data: (Int, Double?, Int?)? = await withCheckedContinuation { cont in
                pedometer.queryPedometerData(from: seg.start, to: seg.end) { d, _ in
                    guard let d else { cont.resume(returning: nil); return }
                    cont.resume(returning: (d.numberOfSteps.intValue, d.distance?.doubleValue, d.floorsAscended?.intValue))
                }
            }
            var kind = seg.kind
            let minutes = max(1, Int((seg.end.timeIntervalSince(seg.start) / 60).rounded()))
            if kind != .cycling {
                guard let d = data, Double(d.0) / Double(minutes) >= 45 else { continue }  // too slow to count
            }
            // Lots of climbing on foot = a hike.
            if kind == .walking, let floors = data?.2, floors >= 20 { kind = .hiking }

            var w = Workout(name: "\(kind.label) · auto", start: seg.start, end: seg.end,
                            activity: kind, loggedMinutes: minutes,
                            loggedCalories: store.estimateCalories(kind, minutes: minutes),
                            steps: kind == .cycling ? nil : data?.0,
                            distanceMeters: kind == .cycling ? nil : data?.1)
            if let floors = data?.2, floors > 0 { w.elevationGain = Double(floors) * 3 }
            w.autoDetected = true
            store.workouts.append(w)
            added += 1
        }
        if added > 0 {
            store.workouts.sort { $0.start > $1.start }
            store.show(Toast(message: "Auto-tracked \(added) session\(added == 1 ? "" : "s") from your movement"))
        }
        lastImportCount = added
        lastChecked = to
    }

    private struct Segment { var kind: ActivityType; var start: Date; var end: Date }

    private static func kind(of a: CMMotionActivity) -> ActivityType? {
        guard a.confidence != .low else { return nil }
        if a.running { return .running }
        if a.cycling { return .cycling }
        if a.walking { return .walking }
        return nil
    }

    /// Turns activity changes into continuous sessions (short breaks are bridged).
    private static func segments(from activities: [CMMotionActivity], until end: Date) -> [Segment] {
        var raw: [Segment] = []
        for (i, a) in activities.enumerated() {
            guard let k = kind(of: a) else { continue }
            let segEnd = i + 1 < activities.count ? activities[i + 1].startDate : end
            raw.append(Segment(kind: k, start: a.startDate, end: segEnd))
        }
        var merged: [Segment] = []
        for s in raw {
            if var last = merged.last, last.kind == s.kind, s.start.timeIntervalSince(last.end) < 180 {
                last.end = s.end
                merged[merged.count - 1] = last
            } else {
                merged.append(s)
            }
        }
        return merged.filter { s in
            let min = s.end.timeIntervalSince(s.start) / 60
            switch s.kind {
            case .running: return min >= 5
            case .cycling: return min >= 8
            default: return min >= 10
            }
        }
    }

    // MARK: Live auto-start / auto-pause

    /// Watches the motion activity while FitTrack is running.
    func watch(motion: MotionTracker, routes: RouteTracker, store: WorkoutStore) {
        watcher = Timer.publish(every: 10, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self, weak motion, weak routes, weak store] _ in
                guard let self, let motion, let routes, let store else { return }
                self.tick(motion: motion, routes: routes, store: store)
            }
    }

    private func tick(motion: MotionTracker, routes: RouteTracker, store: WorkoutStore) {
        let label = motion.activity?.label
        let now = Date()
        let kind: ActivityType? = label == "Running" ? .running : label == "Cycling" ? .cycling : label == "Walking" ? .walking : nil

        if kind != nil {
            stillSince = nil
            if kind != movingKind { movingKind = kind; movingSince = now }
        } else {
            movingKind = nil
            movingSince = nil
            if label == "Still" || label == "In a vehicle" {
                if stillSince == nil { stillSince = now }
            }
        }

        if let s = routes.session {
            guard autoPause else { return }
            // Auto-pause after 45 s still; resume as soon as you move again.
            if let still = stillSince, now.timeIntervalSince(still) >= 45, s.pausedAt == nil {
                routes.setAutoPaused(true)
            } else if kind != nil, s.autoPaused {
                routes.setAutoPaused(false)
            }
            // An auto-started session ends itself after 5 minutes still (or in a vehicle).
            if s.autoStarted, let still = stillSince, now.timeIntervalSince(still) >= 300,
               let done = routes.finish() {
                store.logRoute(done)
            }
            return
        }

        // Auto-start: moving the same way for 90 s, nothing else running, location allowed.
        guard autoStart, routes.access == .allowed, store.active == nil, motion.session == nil,
              let k = movingKind, let since = movingSince, now.timeIntervalSince(since) >= 90 else { return }
        routes.start(k, auto: true)
        movingSince = nil
        store.show(Toast(message: "Started tracking your \(k.label.lowercased()) automatically", actionTitle: "Cancel") {
            [weak routes] in routes?.discard()
        })
    }
}

/// Settings for automatic tracking (You tab).
struct AutoTrackingCard: View {
    @EnvironmentObject var auto: AutoTracker
    @EnvironmentObject var motion: MotionTracker
    @EnvironmentObject var routes: RouteTracker
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        PremiumCard(glow: Ink.aqua) {
            HStack(spacing: 14) {
                IconBadge(symbol: "figure.walk.motion", tint: Ink.aqua, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Overline("Automatic tracking", color: Ink.aqua)
                    Text("FitTrack notices when you move")
                        .font(.titleMedium)
                        .foregroundStyle(Ink.text)
                }
            }

            if motion.access != .allowed {
                Text("Needs motion access to recognise walking, running and cycling.")
                    .font(.bodySmall)
                    .foregroundStyle(Ink.text2)
                    .padding(.top, 12)
                GradientButton(title: "Allow motion access", symbol: "sensor.fill", colors: Brand.aqua) {
                    motion.start()
                }
                .padding(.top, 12)
            }

            VStack(spacing: 0) {
                toggle("Log sessions automatically",
                       "Walks, runs, hikes and rides from your iPhone's motion history (last 7 days).",
                       $auto.importEnabled)
                HairlineDivider()
                toggle("Start GPS when you start moving",
                       "With FitTrack open, tracking starts after 90 s of walking, running or cycling.",
                       $auto.autoStart)
                HairlineDivider()
                toggle("Auto-pause when you stop",
                       "Pauses GPS tracking while you stand still and resumes when you move.",
                       $auto.autoPause)
            }
            .padding(.top, 10)
            .opacity(motion.access == .allowed ? 1 : 0.5)

            if motion.access == .allowed && auto.importEnabled {
                Button {
                    Task { await auto.importHistory(into: store) }
                } label: {
                    Label(auto.lastImportCount.map { $0 == 0 ? "Up to date · check again" : "Added \($0) · check again" }
                          ?? "Check for sessions now", systemImage: "arrow.clockwise")
                        .font(.labelLarge)
                        .foregroundStyle(Ink.aqua)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
    }

    private func toggle(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.titleMedium)
                    .foregroundStyle(Ink.text)
                Text(detail)
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text2)
            }
        }
        .tint(Ink.aqua)
        .padding(.vertical, 10)
        .disabled(motion.access != .allowed)
    }
}
