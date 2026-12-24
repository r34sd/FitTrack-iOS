import ActivityKit
import Combine
import Foundation

/// Lock Screen Live Activity for a running session. The widget target has an identical copy of this type.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Session start shifted by paused time, so `Text(timerInterval:)` ticks the moving time.
        var timerStart: Date
        /// Set while paused: the frozen moving time.
        var pausedElapsed: TimeInterval?
        var distance: Double?
        var steps: Int?
        var detail: String?
        var detailLabel: String?
    }

    var kind: String      // "GPS", "Sensors", "Strength"
    var title: String
    var symbol: String
    var useKm: Bool
}

/// What's running right now, in a form both the widget snapshot and the Live Activity can use.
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

    /// Same session, ignoring the numbers that change every second.
    func sameShape(as other: LiveInfo?) -> Bool {
        guard let o = other else { return false }
        return kind == o.kind && start == o.start && title == o.title && (pausedElapsed == nil) == (o.pausedElapsed == nil)
    }
}

@MainActor
enum LiveSessionInfo {
    static func current(store: WorkoutStore, motion: MotionTracker, routes: RouteTracker) -> LiveInfo? {
        let now = Date()
        if let s = routes.session {
            let moving = s.moving(at: now)
            let cycling = s.type == .cycling
            // While following a line, how far is left matters more than the pace.
            let left = s.guide?.progress.map { distanceString($0.remaining, useKm: store.useKg) }
            return LiveInfo(
                kind: "GPS", title: s.type.label, symbol: s.type.symbol, start: s.start,
                timerStart: now.addingTimeInterval(-moving),
                pausedElapsed: s.pausedAt != nil ? moving : nil,
                distance: s.distance, steps: s.steps > 0 ? s.steps : nil,
                detail: left ?? (cycling ? speedString(s.speed, useKm: store.useKg)
                                         : paceString(s.speed.flatMap { $0 > 0.3 ? 1 / $0 : nil }, useKm: store.useKg)),
                detailLabel: left != nil ? (s.guide?.back == true ? "to start" : "to end")
                    : cycling ? (store.useKg ? "km/h" : "mph") : (store.useKg ? "/km" : "/mi"))
        }
        if let s = motion.session {
            return LiveInfo(
                kind: "Sensors", title: s.type.label, symbol: s.type.symbol, start: s.start,
                timerStart: s.start, pausedElapsed: nil,
                distance: s.distance, steps: s.steps,
                detail: paceString(s.pace, useKm: store.useKg), detailLabel: store.useKg ? "/km" : "/mi")
        }
        if let w = store.active {
            return LiveInfo(
                kind: "Strength", title: w.name, symbol: "figure.strengthtraining.traditional", start: w.start,
                timerStart: w.start, pausedElapsed: nil, distance: nil, steps: nil,
                detail: "\(w.completedSets)", detailLabel: "sets")
        }
        return nil
    }
}

/// Starts, updates and ends the Lock Screen Live Activity to mirror the running session.
@MainActor
final class LiveActivityController {
    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastInfo: LiveInfo?
    private var lastPush = Date.distantPast
    private var cancellable: AnyCancellable?

    func start(store: WorkoutStore, motion: MotionTracker, routes: RouteTracker) {
        // Pick up an activity left over from a previous launch.
        activity = Activity<WorkoutActivityAttributes>.activities.first
        cancellable = store.objectWillChange
            .merge(with: motion.objectWillChange, routes.objectWillChange)
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self, weak store, weak motion, weak routes] _ in
                guard let self, let store, let motion, let routes else { return }
                // objectWillChange fires before the change lands; read the new values on the next turn.
                DispatchQueue.main.async {
                    self.sync(LiveSessionInfo.current(store: store, motion: motion, routes: routes), useKm: store.useKg)
                }
            }
        sync(LiveSessionInfo.current(store: store, motion: motion, routes: routes), useKm: store.useKg)
    }

    private func sync(_ info: LiveInfo?, useKm: Bool) {
        guard let info else {
            if let a = activity {
                activity = nil
                lastInfo = nil
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        let state = WorkoutActivityAttributes.ContentState(
            timerStart: info.timerStart, pausedElapsed: info.pausedElapsed,
            distance: info.distance, steps: info.steps, detail: info.detail, detailLabel: info.detailLabel)

        if activity == nil || !(lastInfo.map { $0.kind == info.kind && $0.start == info.start } ?? false) {
            // New session: replace any old activity.
            if let old = activity { Task { await old.end(nil, dismissalPolicy: .immediate) } }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let attrs = WorkoutActivityAttributes(kind: info.kind, title: info.title, symbol: info.symbol, useKm: useKm)
            activity = try? Activity.request(attributes: attrs, content: .init(state: state, staleDate: nil))
            lastInfo = info
            lastPush = Date()
            return
        }

        // Same session: push changes, but numbers at most every 3 s (pause/resume right away).
        guard info != lastInfo else { return }
        let urgent = !info.sameShape(as: lastInfo)
        guard urgent || Date().timeIntervalSince(lastPush) >= 3 else { return }
        lastInfo = info
        lastPush = Date()
        let a = activity
        Task { await a?.update(.init(state: state, staleDate: nil)) }
    }
}
