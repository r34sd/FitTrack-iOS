import CoreLocation
import CoreMotion
import MapKit
import SwiftUI
import UserNotifications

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
        /// The line being followed: a planned route, a saved one, or the way back.
        var guide: PathGuide? = nil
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
    private let saver = TrackSaver()
    private var savedAt = Date.distantPast
    /// Called when a session finishes by itself (end of the stamina test).
    var onAutoFinish: ((Session) -> Void)?
    /// Shows a short message in the app.
    var onMessage: ((String) -> Void)?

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

    func start(_ type: ActivityType, guide: PathGuide? = nil, testDuration: TimeInterval? = nil, auto: Bool = false) {
        guard session == nil else { return }
        var s = Session(type: type, start: Date())
        s.guide = guide
        s.testDuration = testDuration
        s.autoStarted = auto
        if guide != nil { askToNotify() }
        run(s)
    }

    /// Brings back a walk that was cut off because the app was closed or the phone switched off.
    func restore() {
        guard session == nil, let t = saver.read(), let type = ActivityType(rawValue: t.type) else { return }
        let now = Date()
        var s = Session(type: type, start: t.start)
        s.points = t.points.map(\.coordinate)
        s.altitudes = t.altitudes
        s.maxAltitude = t.maxAltitude
        s.distance = t.distance
        s.elevationGain = t.elevationGain
        s.steps = t.steps
        s.autoStarted = t.autoStarted
        s.autoPaused = t.autoPaused
        s.pausedTotal = t.pausedTotal
        s.guide = t.guide.flatMap { PathGuide($0, back: t.back) }
        // After a short break carry on by itself; after a long one wait to be resumed.
        if t.pausedAt == nil, now.timeIntervalSince(t.savedAt) < 30 * 60 {
            s.pausedTotal += max(0, now.timeIntervalSince(t.savedAt))
        } else {
            s.pausedAt = t.pausedAt ?? t.savedAt
        }
        run(s)
        onMessage?("Your \(type.label.lowercased()) session was recovered. "
            + (s.pausedAt == nil ? "Still recording." : s.autoPaused ? "It continues when you move." : "It's paused."))
    }

    private func run(_ s: Session) {
        session = s
        save()
        let type = s.type
        lastLocation = nil
        altBaseline = nil
        startBarometer()
        if let limit = s.testDuration {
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

    /// Keeps the walk on disk, so it survives the app being closed or the battery dying.
    private func save() {
        guard let s = session else { return }
        savedAt = Date()
        saver.save(SavedTrack(type: s.type.rawValue, start: s.start, savedAt: savedAt, pausedAt: s.pausedAt, pausedTotal: s.pausedTotal,
                              autoPaused: s.autoPaused, points: s.points.map(RoutePoint.init), altitudes: s.altitudes,
                              maxAltitude: s.maxAltitude, distance: s.distance, elevationGain: s.elevationGain, steps: s.steps,
                              autoStarted: s.autoStarted, guide: s.guide?.points, back: s.guide?.back == true))
    }

    // MARK: Guiding

    /// Guides the user back to the start along the track they walked. Works without internet.
    func takeMeBack() {
        guard let s = session else { return }
        let here = location.map { RoutePoint($0.coordinate) }
        var guide = PathGuide.wayBack(s.points.map(RoutePoint.init) + (here.map { [$0] } ?? []))
        if let here { guide?.update(here) }
        session?.guide = guide
        save()
        askToNotify()
    }

    func stopGuiding() {
        session?.guide = nil
        save()
    }

    private func updateGuide(_ here: CLLocation) {
        guard let guide = session?.guide, here.horizontalAccuracy >= 0, here.horizontalAccuracy <= 30,
              abs(here.timestamp.timeIntervalSinceNow) < 15 else { return }
        var next = guide
        let now = next.update(RoutePoint(here.coordinate))
        session?.guide = next
        if now.arrived {
            if guide.progress?.arrived != true { alert(guide.back ? "You're back where you started." : "You've reached the end of the route.") }
        } else if now.offPath, guide.progress?.offPath == false {
            alert("You've left the line. Head \(compassPoint(now.direction)) to rejoin it.")
        }
    }

    /// Vibrates and shows a message, as a notification when the phone is locked or another app is open.
    private func alert(_ message: String) {
        if UIApplication.shared.applicationState == .active {
            Haptics.phase()
            onMessage?(message)
        } else {
            let content = UNMutableNotificationContent()
            content.title = "FitTrack"
            content.body = message
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.alertID, content: content, trigger: nil))
        }
    }

    nonisolated static let alertID = "route-guide"

    private func askToNotify() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Pause & finish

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
        save()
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
            save()
        } else if !paused && s.autoPaused && s.pausedAt != nil {
            togglePause()
            session?.autoPaused = false
            save()
        }
    }

    private func stopSessionHardware() {
        saver.clear()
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
        record(locations)
        updateGuide(newest)
        if session != nil, Date().timeIntervalSince(savedAt) > 10 { save() }
    }

    private func record(_ locations: [CLLocation]) {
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
        // Keep a light copy of the track, always with its start and end.
        let all = s.points.map(RoutePoint.init)
        let kept = thinnedIndices(all)
        let pts = kept.map { all[$0] }
        let alts = kept.compactMap { $0 < s.altitudes.count ? s.altitudes[$0] : nil }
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
        (route ?? []).map(\.coordinate)
    }
}

extension RoutePoint {
    init(_ c: CLLocationCoordinate2D) { self.init(lat: c.latitude, lon: c.longitude) }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

extension PathGuide {
    /// Follows a route planned by Apple Maps.
    init?(_ route: MKRoute?) {
        guard let line = route?.polyline else { return nil }
        self.init((0..<line.pointCount).map { RoutePoint(line.points()[$0].coordinate) })
    }
}
