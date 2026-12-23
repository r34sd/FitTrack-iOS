import CoreMotion
import SwiftUI

struct StepDay: Identifiable {
    let day: Date
    let steps: Int
    var id: Date { day }
}

/// Steps, distance, floors and activity from the iPhone's motion coprocessor (Core Motion),
/// plus live sensor-tracked walk/run sessions.
@MainActor
final class MotionTracker: ObservableObject {
    enum Access { case notAsked, allowed, denied, unavailable }

    struct LiveSession {
        let type: ActivityType
        let start: Date
        var steps = 0
        var distance: Double = 0          // metres
        var cadence: Double? = nil        // steps per second
        var pace: Double? = nil           // seconds per metre
    }

    @Published private(set) var access: Access
    @Published private(set) var stepsToday = 0
    @Published private(set) var distanceToday: Double = 0   // metres
    @Published private(set) var floorsToday = 0
    @Published private(set) var week: [StepDay] = []
    @Published private(set) var activity: (label: String, symbol: String)?
    @Published private(set) var session: LiveSession?

    private let pedometer = CMPedometer()
    private let sessionPedometer = CMPedometer()
    private let activityManager = CMMotionActivityManager()
    private var trackingDay: Date?

    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }

    init() {
        if !CMPedometer.isStepCountingAvailable() {
            access = .unavailable
        } else {
            switch CMPedometer.authorizationStatus() {
            case .authorized: access = .allowed
            case .denied, .restricted: access = .denied
            default: access = .notAsked
            }
        }
    }

    /// Starts tracking. The first call shows iOS's Motion & Fitness permission prompt.
    func start() {
        guard access != .unavailable else { return }
        let today = Calendar.current.startOfDay(for: Date())
        if trackingDay == today { return }
        trackingDay = today
        pedometer.stopUpdates()

        // Asking for data is what triggers the permission prompt.
        pedometer.queryPedometerData(from: today, to: Date()) { [weak self] data, error in
            let steps = data?.numberOfSteps.intValue
            let distance = data?.distance?.doubleValue
            let floors = data?.floorsAscended?.intValue
            let denied = Self.isAuthError(error)
            Task { @MainActor in
                guard let self else { return }
                if denied { self.denied(); return }
                self.access = .allowed
                if let steps { self.stepsToday = steps }
                if let distance { self.distanceToday = distance }
                if let floors { self.floorsToday = floors }
                self.startLiveToday(from: today)
                self.loadWeek()
                self.startActivity()
            }
        }
    }

    /// Call when the app comes back to the foreground (handles midnight rollover).
    func refresh() {
        guard access == .allowed else {
            // The user may have switched access on in Settings.
            if access == .denied, CMPedometer.authorizationStatus() == .authorized {
                access = .notAsked
                start()
            }
            return
        }
        trackingDay = nil
        start()
    }

    private func startLiveToday(from today: Date) {
        pedometer.startUpdates(from: today) { [weak self] data, _ in
            guard let data else { return }
            let steps = data.numberOfSteps.intValue
            let distance = data.distance?.doubleValue
            let floors = data.floorsAscended?.intValue
            Task { @MainActor in
                guard let self else { return }
                self.stepsToday = steps
                if let distance { self.distanceToday = distance }
                if let floors { self.floorsToday = floors }
                if let last = self.week.indices.last { self.week[last] = StepDay(day: self.week[last].day, steps: steps) }
            }
        }
    }

    /// Steps for the last 7 days (the motion chip keeps 7 days of history).
    private func loadWeek() {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        week = days.map { StepDay(day: $0, steps: 0) }
        for (i, day) in days.enumerated() {
            let end = min(cal.date(byAdding: .day, value: 1, to: day) ?? Date(), Date())
            pedometer.queryPedometerData(from: day, to: end) { [weak self] data, _ in
                let steps = data?.numberOfSteps.intValue ?? 0
                Task { @MainActor in
                    guard let self, i < self.week.count, self.week[i].day == day else { return }
                    self.week[i] = StepDay(day: day, steps: steps)
                }
            }
        }
    }

    private func startActivity() {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        activityManager.stopActivityUpdates()
        activityManager.startActivityUpdates(to: .main) { [weak self] a in
            guard let a else { return }
            let value: (String, String)?
            if a.running { value = ("Running", "figure.run") }
            else if a.cycling { value = ("Cycling", "figure.outdoor.cycle") }
            else if a.walking { value = ("Walking", "figure.walk") }
            else if a.automotive { value = ("In a vehicle", "car.fill") }
            else if a.stationary { value = ("Still", "figure.stand") }
            else { value = nil }
            Task { @MainActor in self?.activity = value.map { (label: $0.0, symbol: $0.1) } }
        }
    }

    private func denied() {
        access = .denied
        trackingDay = nil
        pedometer.stopUpdates()
        activityManager.stopActivityUpdates()
    }

    nonisolated private static func isAuthError(_ error: Error?) -> Bool {
        guard let e = error as NSError?, e.domain == CMErrorDomain else { return false }
        return e.code == Int(CMErrorMotionActivityNotAuthorized.rawValue)
            || e.code == Int(CMErrorNotAuthorized.rawValue)
    }

    // MARK: Live session

    func startSession(_ type: ActivityType) {
        guard session == nil else { return }
        if access == .notAsked { start() }
        let s = LiveSession(type: type, start: Date())
        session = s
        sessionPedometer.startUpdates(from: s.start) { [weak self] data, error in
            let denied = Self.isAuthError(error)
            let steps = data?.numberOfSteps.intValue
            let distance = data?.distance?.doubleValue
            let cadence = data?.currentCadence?.doubleValue
            let pace = data?.currentPace?.doubleValue
            Task { @MainActor in
                guard let self else { return }
                if denied { self.denied(); return }
                guard self.session != nil else { return }
                if let steps { self.session?.steps = steps }
                if let distance { self.session?.distance = distance }
                self.session?.cadence = cadence
                self.session?.pace = pace
            }
        }
    }

    /// Ends the live session and returns what was recorded.
    func finishSession() -> LiveSession? {
        sessionPedometer.stopUpdates()
        let s = session
        session = nil
        return s
    }

    func discardSession() {
        sessionPedometer.stopUpdates()
        session = nil
    }
}

// MARK: - Formatting

func distanceString(_ metres: Double, useKm: Bool) -> String {
    if useKm {
        return metres < 1000 ? "\(Int(metres)) m" : String(format: "%.2f km", metres / 1000)
    }
    return String(format: "%.2f mi", metres / 1609.344)
}

/// Pace from seconds-per-metre, as min/km or min/mi.
func paceString(_ secondsPerMetre: Double?, useKm: Bool) -> String {
    guard let s = secondsPerMetre, s > 0, s.isFinite else { return "–" }
    let perUnit = s * (useKm ? 1000 : 1609.344)
    guard perUnit < 3600 else { return "–" }
    return String(format: "%d:%02d", Int(perUnit) / 60, Int(perUnit) % 60)
}
