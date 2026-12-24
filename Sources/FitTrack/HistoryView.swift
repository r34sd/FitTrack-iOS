import Charts
import SwiftUI

/// Elevation profile with climb stats and, for hikes, a difficulty rating.
struct ElevationCard: View {
    let altitudes: [Double]
    let gain: Double?
    let distance: Double?
    let isHike: Bool
    let minutes: Int

    private var difficulty: (String, Color)? {
        guard isHike || (gain ?? 0) > 100, let d = distance else { return nil }
        // Distance in km plus 1 "km" per 100 m of climb (like Naismith's rule).
        let effort = d / 1000 + (gain ?? 0) / 100
        switch effort {
        case ..<6: return ("Easy", Color.green)
        case ..<12: return ("Moderate", Ink.aqua)
        case ..<18: return ("Hard", Ink.gold)
        default: return ("Very hard", Ink.ember)
        }
    }

    var body: some View {
        let lo = altitudes.min() ?? 0
        let hi = altitudes.max() ?? 0
        PremiumCard(padding: 18, radius: 24) {
            HStack {
                Overline("Elevation", color: Ink.gold)
                Spacer()
                if let diff = difficulty {
                    Text(diff.0)
                        .font(.labelMedium)
                        .foregroundStyle(diff.1)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(diff.1.opacity(0.14), in: Capsule())
                }
            }
            Chart(Array(altitudes.enumerated()), id: \.offset) { i, alt in
                AreaMark(x: .value("Point", i), yStart: .value("Base", lo - 5), yEnd: .value("Altitude", alt))
                    .foregroundStyle(LinearGradient(colors: [Ink.gold.opacity(0.5), Ink.gold.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Point", i), y: .value("Altitude", alt))
                    .foregroundStyle(Ink.gold)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: (lo - 5)...(hi + 5))
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Ink.hairline)
                    AxisValueLabel().foregroundStyle(Ink.text3)
                }
            }
            .frame(height: 130)
            .padding(.top, 12)

            HStack(spacing: 0) {
                stat("\(Int(gain ?? 0)) m", "climb")
                stat("\(Int(hi)) m", "highest")
                stat("\(Int(hi - lo)) m", "range")
            }
            .padding(.top, 12)
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v)
                .font(.titleMedium.monospacedDigit())
                .foregroundStyle(Ink.text)
            Overline(l)
        }
        .frame(maxWidth: .infinity)
    }
}

struct WorkoutDetail: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var routes: RouteTracker
    @EnvironmentObject var motion: MotionTracker
    let workout: Workout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PremiumCard(glow: Ink.ember) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: workout.kind.symbol, tint: Ink.ember, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Overline(workout.kind.label, color: Ink.ember)
                            Text(workout.name)
                                .font(.titleLarge)
                                .foregroundStyle(Ink.text)
                            Text(workout.start.formatted(date: .abbreviated, time: .shortened))
                                .font(.bodySmall)
                                .foregroundStyle(Ink.text2)
                        }
                    }
                    HStack(spacing: 0) {
                        metric("\(workout.activeMinutes)", "min")
                        metric("\(store.calories(of: workout))", "kcal")
                        if workout.isStrengthSession {
                            metric("\(workout.completedSets)", "sets")
                            metric(store.fmt(workout.volume), store.unit)
                        }
                    }
                    .padding(.top, 20)
                    if workout.steps != nil || workout.distanceMeters != nil {
                        HStack(spacing: 0) {
                            if let steps = workout.steps { metric(steps.formatted(), "steps") }
                            if let d = workout.distanceMeters {
                                metric(distanceString(d, useKm: store.useKg), "distance")
                                metric(paceString(workout.duration / max(d, 1), useKm: store.useKg),
                                       store.useKg ? "pace /km" : "pace /mi")
                            }
                        }
                        .padding(.top, 16)
                    }
                }

                if let vo2 = workout.staminaTestVO2 {
                    PremiumCard(glow: Ink.gold, padding: 18, radius: 24) {
                        Overline("Stamina test result", color: Ink.gold)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(format: "%.0f", vo2))
                                .font(.displaySmall)
                                .foregroundStyle(Ink.text)
                            Text("VO₂max · \(store.vo2Rating(vo2))")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.gold)
                        }
                        .padding(.top, 4)
                        Text("Estimated from \(distanceString(workout.distanceMeters ?? 0, useKm: store.useKg)) in 12 minutes (Cooper test). Retest every 4–8 weeks to see your stamina improve.")
                            .font(.bodySmall)
                            .foregroundStyle(Ink.text2)
                            .padding(.top, 4)
                    }
                }

                if workout.route != nil {
                    RouteMapView(coordinates: workout.routeCoordinates)
                    followButtons
                }

                if let alts = workout.altitudes, alts.count > 2 {
                    ElevationCard(altitudes: alts, gain: workout.elevationGain,
                                  distance: workout.distanceMeters, isHike: workout.kind == .hiking,
                                  minutes: workout.activeMinutes)
                } else if let climb = workout.elevationGain {
                    Label("\(Int(climb)) m climbed", systemImage: "mountain.2.fill")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text2)
                        .padding(.horizontal, 4)
                }

                ForEach(workout.exercises) { ex in
                    PremiumCard(padding: 18, radius: 24) {
                        HStack(spacing: 10) {
                            Image(systemName: ex.muscle.symbol)
                                .foregroundStyle(Ink.ember)
                            Text(ex.name)
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                        }
                        .padding(.bottom, 8)
                        ForEach(Array(ex.sets.enumerated()), id: \.element.id) { index, s in
                            if index > 0 { HairlineDivider() }
                            HStack {
                                Text("Set \(index + 1)")
                                    .foregroundStyle(Ink.text2)
                                Spacer()
                                Text("\(store.fmt(s.weight)) \(store.unit) × \(s.reps)")
                                    .monospacedDigit()
                                    .foregroundStyle(Ink.text)
                            }
                            .font(.system(size: 15))
                            .padding(.vertical, 9)
                        }
                    }
                }

                if workout.isStrengthSession {
                    GradientButton(title: "Repeat this workout", symbol: "arrow.clockwise",
                                   enabled: store.active == nil) {
                        store.repeatWorkout(workout)
                    }
                    .padding(.top, 6)
                    if store.active != nil {
                        Text("Finish your current workout first.")
                            .font(.labelMedium)
                            .foregroundStyle(Ink.text3)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .inkScreen()
        .navigationTitle(workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Ink.bg, for: .navigationBar)
    }

    /// Follow a saved line again, or back to where it started.
    private var followButtons: some View {
        let points = workout.route ?? []
        let type: ActivityType = workout.kind.usesGPS ? workout.kind : .walking
        let free = routes.session == nil && motion.session == nil
        func follow(_ guide: PathGuide?) {
            routes.start(type, guide: guide)
            store.selectedTab = 2
        }
        return VStack(spacing: 10) {
            GradientButton(title: "Guide me back to the start", symbol: "arrow.uturn.backward", colors: Brand.aqua, enabled: free) {
                follow(PathGuide(points.reversed(), back: true))
            }
            OutlineButton(title: "Follow this route again", symbol: "point.topleft.down.curvedto.point.bottomright.up") {
                follow(PathGuide(points))
            }
            .disabled(!free)
            .opacity(free ? 1 : 0.4)
            Text(free ? "This line is saved on your iPhone, so both work without internet." : "Finish your current session first.")
                .font(.labelMedium)
                .foregroundStyle(Ink.text3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headlineSmall)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Overline(label)
        }
        .frame(maxWidth: .infinity)
    }
}
