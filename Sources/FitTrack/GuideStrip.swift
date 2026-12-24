import CoreLocation
import Network
import SwiftUI

/// Which way to go, how far is left, and a warning when off the line.
struct GuideStrip: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var routes: RouteTracker
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var compass = Compass()
    let guide: PathGuide

    private var visible: Bool { store.selectedTab == 2 && scenePhase == .active }

    var body: some View {
        let p = guide.progress
        let tint = p?.offPath == true && p?.arrived != true ? Ink.gold : Ink.aqua
        HStack(spacing: 12) {
            icon(p, tint: tint)
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(p))
                    .font(.titleMedium)
                    .foregroundStyle(Ink.text)
                if let p, !p.arrived {
                    Text(p.offPath ? "\(distance(p.offBy)) off the line. Head \(compassPoint(p.direction)) to rejoin it."
                                   : "Head \(compassPoint(p.direction))")
                        .font(.bodySmall)
                        .foregroundStyle(p.offPath ? Ink.gold : Ink.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            RoundIconButton(symbol: "xmark", size: 36, container: .clear, tint: Ink.text2) { routes.stopGuiding() }
                .accessibilityLabel("Stop guiding")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(tint.opacity(0.35)))
        .onAppear { compass.run(visible) }
        .onChange(of: visible) { _, on in compass.run(on) }
        .onDisappear { compass.run(false) }
    }

    @ViewBuilder
    private func icon(_ p: PathGuide.Progress?, tint: Color) -> some View {
        if p?.arrived == true {
            Image(systemName: "flag.fill").font(.system(size: 24)).foregroundStyle(tint)
        } else if let p, let heading = compass.heading {
            // The arrow turns with the phone. While the compass is unreliable, only the words are shown.
            Image(systemName: "location.north.fill").font(.system(size: 28)).foregroundStyle(tint)
                .rotationEffect(.degrees(p.direction - heading))
        } else {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up").font(.system(size: 22)).foregroundStyle(tint)
        }
    }

    private func title(_ p: PathGuide.Progress?) -> String {
        let goal = guide.back ? "start" : "end"
        guard let p else { return "Finding you on the route…" }
        return p.arrived ? "You're at the \(goal)" : "\(distance(p.remaining)) to the \(goal)"
    }

    private func distance(_ metres: Double) -> String { distanceString(metres, useKm: store.useKg) }
}

/// Which way the top of the phone points, in degrees from true north. Nil while the compass is unreliable.
@MainActor
private final class Compass: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var heading: Double?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 3
    }

    func run(_ on: Bool) {
        guard CLLocationManager.headingAvailable() else { return }
        if on { manager.startUpdatingHeading() } else { manager.stopUpdatingHeading(); heading = nil }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading new: CLHeading) {
        let value = new.trueHeading >= 0 ? new.trueHeading : new.magneticHeading
        let reliable = new.headingAccuracy >= 0 && new.headingAccuracy <= 45
        Task { @MainActor in self.heading = reliable ? value : nil }
    }

    nonisolated func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }
}

/// Whether there's an internet connection.
@MainActor
final class Connection: ObservableObject {
    @Published private(set) var offline = false
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in self?.offline = offline }
        }
        monitor.start(queue: .main)
    }

    deinit { monitor.cancel() }
}
