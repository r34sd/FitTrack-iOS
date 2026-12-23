import Combine
import Foundation
import WidgetKit

/// What the Home Screen widget shows. The widget target has an identical copy of this struct.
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
    /// The session running right now, if any.
    var live: LiveInfo? = nil
}

/// Folder shared between the app and its widget (an App Group).
enum SharedContainer {
    /// xtool may prefix the group ID with your team, so try the likely names.
    static var url: URL? {
        var ids = ["group.com.example.FitTrack"]
        let parts = (Bundle.main.bundleIdentifier ?? "").split(separator: ".")
        // App: XTL-TEAM.com.example.FitTrack   Widget: XTL-TEAM.com.example.FitTrack.<ext>
        for n in stride(from: parts.count, through: 3, by: -1) {
            ids.append("group." + parts.prefix(n).joined(separator: "."))
        }
        for id in ids {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
                return url
            }
        }
        return nil
    }

    static var snapshotURL: URL? { url?.appendingPathComponent("widget.json") }
}

@MainActor
final class WidgetBridge {
    private var cancellable: AnyCancellable?
    private var lastStructure: Data?
    private var lastLive: LiveInfo?
    private var lastSteps: Int?
    private var lastReload = Date.distantPast
    private var pendingReload: Task<Void, Never>?

    /// How often the widget may refresh just because live numbers (distance, steps) moved.
    /// The timer on the widget ticks by itself in between.
    private let liveRefresh: TimeInterval = 30

    func start(store: WorkoutStore, motion: MotionTracker, routes: RouteTracker) {
        cancellable = store.objectWillChange
            .merge(with: motion.objectWillChange, routes.objectWillChange)
            .throttle(for: .seconds(2), scheduler: RunLoop.main, latest: true)
            .sink { [weak self, weak store, weak motion, weak routes] _ in
                guard let store, let motion, let routes else { return }
                DispatchQueue.main.async { self?.write(store: store, motion: motion, routes: routes) }
            }
        write(store: store, motion: motion, routes: routes)
    }

    func write(store: WorkoutStore, motion: MotionTracker, routes: RouteTracker, force: Bool = false) {
        let live = LiveSessionInfo.current(store: store, motion: motion, routes: routes)
        let snap = WidgetSnapshot(
            date: Date(),
            minutes: store.todayMinutes,
            goalMinutes: store.dailyGoalMinutes,
            calories: store.todayCalories,
            sessions: store.todayWorkouts.count,
            streak: store.dayStreak,
            water: store.waterGlasses,
            waterGoal: store.waterGoal,
            steps: motion.access == .allowed ? motion.stepsToday : nil,
            stepGoal: store.stepGoal,
            distance: motion.access == .allowed ? motion.distanceToday : nil,
            useKm: store.useKg,
            live: live)
        guard let url = SharedContainer.snapshotURL,
              let data = try? JSONEncoder().encode(snap) else { return }

        // "Structure" = everything except the timestamp and the fast-moving live numbers.
        var structure = snap
        structure.date = .distantPast
        structure.steps = nil
        structure.distance = nil
        if var l = structure.live {
            l.timerStart = .distantPast; l.pausedElapsed = l.pausedElapsed == nil ? nil : 0
            l.distance = nil; l.steps = nil; l.detail = nil
            structure.live = l
        }
        let structureKey = try? JSONEncoder().encode(structure)
        let structural = structureKey != lastStructure
        let liveMoved = live != lastLive || snap.steps != lastSteps
        guard force || structural || liveMoved else { return }

        try? data.write(to: url, options: .atomic)
        lastStructure = structureKey
        lastLive = live
        lastSteps = snap.steps

        if force || structural {
            reload()
        } else if Date().timeIntervalSince(lastReload) >= liveRefresh {
            reload()
        } else if pendingReload == nil {
            // Make sure the last numbers reach the widget even if updates stop.
            let wait = liveRefresh - Date().timeIntervalSince(lastReload)
            pendingReload = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.pendingReload = nil
                self?.reload()
            }
        }
    }

    private func reload() {
        pendingReload?.cancel()
        pendingReload = nil
        lastReload = Date()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
