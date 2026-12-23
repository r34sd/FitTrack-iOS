import CoreLocation
import CoreMotion
import MapKit
import SwiftUI

/// GPS tracking for walks, runs and rides (Core Location), plus the user's position for the map.
@MainActor
final class RouteTracker: NSObject, ObservableObject {
    enum Access { case notAsked, allowed, denied }

    struct Session {
        let type: ActivityType
        let start: Date
        var points: [CLLocationCoordinate2D] = []
        var distance: Double = 0          // metres
        var elevationGain: Double = 0     // metres
        var speed: Double? = nil          // m/s, current
        var steps: Int = 0
        var pausedAt: Date? = nil
        var pausedTotal: TimeInterval = 0
        /// Planned route to follow (from the track finder), drawn under the live track.
        var guide: MKRoute? = nil
        /// Altitude (m) for each point, for the elevation profile.
        var altitudes: [Double] = []
        var maxAltitude: Double? = nil
        /// Set for the 12-minute stamina (Cooper) test: the session finishes itself at this moving time.
        var testDuration: TimeInterval? = nil
        /// Started automatically because you began moving.
        var autoStarted = false
        var autoPaused = false

        func moving(at now: Date) -> TimeInterval {
            let paused = pausedTotal + (pausedAt.map { now.timeIntervalSince($0) } ?? 0)
            return max(0, now.timeIntervalSince(start) - paused)
        }
    }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var location: CLLocation?
    @Published private(set) var session: Session?
    @Published private(set) var weakSignal = false

    private let manager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let altimeter = CMAltimeter()
    private var lastLocation: CLLocation?
    private var altBaseline: Double?
    private var usingBarometer = false
    private var testTimer: Timer?
    /// Called when a session finishes by itself (end of the stamina test).
    var onAutoFinish: ((Session) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        updateAccess(manager.authorizationStatus)
    }

    private func updateAccess(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse: access = .allowed
        case .denied, .restricted: access = .denied
        default: access = .notAsked
        }
    }

    /// Ask for permission (first time) and start following the user's position for the map.
    func locate() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: break
        }
    }

    /// Stop GPS when no session is running and the map isn't on screen (saves battery).
    func idle() {
        guard session == nil else { return }
        manager.stopUpdatingLocation()
    }

    // MARK: Session

    func start(_ type: ActivityType, guide: MKRoute? = nil, testDuration: TimeInterval? = nil, auto: Bool = false) {
        guard session == nil else { return }
        var s = Session(type: type, start: Date())
        s.guide = guide
        s.testDuration = testDuration
        s.autoStarted = auto
        session = s
        lastLocation = nil
        altBaseline = nil
        startBarometer()
        if let limit = testDuration {
            testTimer?.invalidate()
            testTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let s = self.session, s.moving(at: Date()) >= limit else { return }
                    Haptics.phase()
                    if let done = self.finish() { self.onAutoFinish?(done) }
                }
            }
        }
        manager.distanceFilter = 3
        manager.allowsBackgroundLocationUpdates = true   // keeps tracking with the screen locked
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = type == .cycling ? .otherNavigation : .fitness
        locate()
        manager.startUpdatingLocation()

        if type != .cycling, CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: s.start) { [weak self] data, _ in
                let steps = data?.numberOfSteps.intValue
                Task { @MainActor in
                    if let steps { self?.session?.steps = steps }
                }
            }
        }
    }

    var isPaused: Bool { session?.pausedAt != nil }

    func togglePause() {
        guard var s = session else { return }
        if let p = s.pausedAt {
            s.pausedTotal += Date().timeIntervalSince(p)
            s.pausedAt = nil
            lastLocation = nil   // don't draw a straight line across the pause
        } else {
            s.pausedAt = Date()
        }
        session = s
    }

    func finish() -> Session? {
        guard var s = session else { return nil }
        if let p = s.pausedAt { s.pausedTotal += Date().timeIntervalSince(p); s.pausedAt = nil }
        stopSessionHardware()
        session = nil
        return s
    }

    func discard() {
        stopSessionHardware()
        session = nil
    }

    /// Barometric altitude is far more precise than GPS for counting climb.
    private func startBarometer() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else { usingBarometer = false; return }
        usingBarometer = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let rel = data?.relativeAltitude.doubleValue else { return }
            Task { @MainActor in self?.handleBarometer(rel) }
        }
    }

    private func handleBarometer(_ relative: Double) {
        guard session != nil, session?.pausedAt == nil else { altBaseline = relative; return }
        guard let base = altBaseline else { altBaseline = relative; return }
        // 1.5 m hysteresis filters out pressure noise.
        if relative - base >= 1.5 {
            session?.elevationGain += relative - base
            altBaseline = relative
        } else if relative < base {
            altBaseline = relative
        }
    }

    /// Pause/resume without user action (auto-pause when you stop moving).
    func setAutoPaused(_ paused: Bool) {
        guard let s = session, s.autoPaused != paused || (paused && s.pausedAt == nil) else { return }
        if paused && s.pausedAt == nil {
            togglePause()
            session?.autoPaused = true
        } else if !paused && s.autoPaused && s.pausedAt != nil {
            togglePause()
            session?.autoPaused = false
        }
    }

    private func stopSessionHardware() {
        testTimer?.invalidate()
        testTimer = nil
        altimeter.stopRelativeAltitudeUpdates()
        pedometer.stopUpdates()
        manager.allowsBackgroundLocationUpdates = false
        manager.distanceFilter = kCLDistanceFilterNone
    }

    fileprivate func handle(_ locations: [CLLocation]) {
        guard let newest = locations.last else { return }
        location = newest
        guard session != nil, session?.pausedAt == nil else { return }
        for loc in locations {
            // Skip inaccurate or stale fixes.
            guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 30,
                  abs(loc.timestamp.timeIntervalSinceNow) < 15 else {
                weakSignal = loc.horizontalAccuracy > 30
                continue
            }
            weakSignal = false
            if let last = lastLocation {
                let d = loc.distance(from: last)
                guard d >= 3 else { continue }   // jitter while standing still
                session?.distance += d
                let climb = loc.altitude - last.altitude
                if !usingBarometer, climb > 0, loc.verticalAccuracy >= 0, loc.verticalAccuracy < 15 {
                    session?.elevationGain += climb
                }
            }
            session?.points.append(loc.coordinate)
            let alt = loc.verticalAccuracy >= 0 && loc.verticalAccuracy < 30 ? loc.altitude : (session?.altitudes.last ?? loc.altitude)
            session?.altitudes.append(alt)
            session?.maxAltitude = max(session?.maxAltitude ?? alt, alt)
            session?.speed = loc.speed >= 0 ? loc.speed : nil
            lastLocation = loc
        }
    }
}

extension RouteTracker: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.updateAccess(status)
            if self.access == .allowed { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.handle(locations) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Saving

extension WorkoutStore {
    func logRoute(_ s: RouteTracker.Session, end: Date = Date()) {
        let moving = s.moving(at: end)
        let minutes = max(1, Int((moving / 60).rounded()))
        // Keep a light copy of the track: points at least ~8 m apart, at most ~1500.
        var pts: [RoutePoint] = []
        var alts: [Double] = []
        var last: CLLocation?
        for (i, c) in s.points.enumerated() {
            let loc = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let l = last, loc.distance(from: l) < 8 { continue }
            pts.append(RoutePoint(lat: c.latitude, lon: c.longitude))
            if i < s.altitudes.count { alts.append(s.altitudes[i]) }
            last = loc
        }
        if pts.count > 1500 {
            let step = Double(pts.count) / 1500
            let idx = stride(from: 0.0, to: Double(pts.count), by: step).map { Int($0) }
            pts = idx.map { pts[$0] }
            if alts.count == s.points.count || alts.count >= (idx.last ?? 0) + 1 { alts = idx.compactMap { $0 < alts.count ? alts[$0] : nil } }
        }
        // 12-minute Cooper test: VO2max = (metres - 504.9) / 44.73.
        var vo2: Double?
        if let limit = s.testDuration, moving >= limit - 15, s.distance > 600 {
            vo2 = min(85, max(10, (s.distance - 504.9) / 44.73))
        }
        let name = vo2 != nil ? "Stamina test" : (s.autoStarted ? "\(s.type.label) · auto" : "\(s.type.label) · map")
        var w = Workout(name: name, start: s.start, end: end,
                        activity: s.type, loggedMinutes: minutes,
                        loggedCalories: estimateCalories(s.type, minutes: minutes),
                        steps: s.steps > 0 ? s.steps : nil,
                        distanceMeters: s.distance > 0 ? s.distance : nil,
                        route: pts.count > 1 ? pts : nil,
                        elevationGain: s.elevationGain > 1 ? s.elevationGain : nil)
        w.altitudes = alts.count > 1 ? alts : nil
        w.staminaTestVO2 = vo2
        w.autoDetected = s.autoStarted ? true : nil
        workouts.insert(w, at: 0)
        if let vo2 {
            show(Toast(message: "Stamina test done · VO₂max ≈ \(Int(vo2.rounded()))"))
        } else {
            show(Toast(message: "\(s.type.label) saved · \(distanceString(s.distance, useKm: useKg)) in \(minutes) min"))
        }
    }
}

func speedString(_ metresPerSecond: Double?, useKm: Bool) -> String {
    guard let v = metresPerSecond, v >= 0 else { return "–" }
    return String(format: "%.1f", v * (useKm ? 3.6 : 2.23694))
}

extension Workout {
    var routeCoordinates: [CLLocationCoordinate2D] {
        (route ?? []).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }
}
