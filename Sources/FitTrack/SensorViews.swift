import SwiftUI

/// Today's steps from the motion sensors (or the button that turns them on).
struct StepsCard: View {
    @EnvironmentObject var motion: MotionTracker
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch motion.access {
        case .unavailable:
            EmptyView()
        case .notAsked:
            PremiumCard(glow: Ink.aqua) {
                HStack(spacing: 14) {
                    IconBadge(symbol: "figure.walk.motion", tint: Ink.aqua, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sensor tracking")
                            .font(.titleMedium)
                            .foregroundStyle(Ink.text)
                        Text("Count steps, distance and floors with your iPhone's motion sensors, and track walks and runs live.")
                            .font(.bodySmall)
                            .foregroundStyle(Ink.text2)
                    }
                }
                GradientButton(title: "Allow sensor tracking", symbol: "sensor.fill", colors: Brand.aqua) {
                    motion.start()
                }
                .padding(.top, 16)
            }
        case .denied:
            PremiumCard {
                HStack(spacing: 14) {
                    IconBadge(symbol: "figure.walk.motion", tint: Ink.text2, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sensor tracking is off")
                            .font(.titleMedium)
                            .foregroundStyle(Ink.text)
                        Text("Turn on Motion & Fitness for FitTrack in Settings to count your steps.")
                            .font(.bodySmall)
                            .foregroundStyle(Ink.text2)
                    }
                }
                OutlineButton(title: "Open Settings", symbol: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .padding(.top, 16)
            }
        case .allowed:
            allowedCard
        }
    }

    private var allowedCard: some View {
        let goal = max(store.stepGoal, 1)
        let progress = min(Double(motion.stepsToday) / Double(goal), 1)
        return PremiumCard(glow: Ink.aqua) {
            HStack {
                Overline("Steps", color: Ink.aqua)
                Spacer()
                if let a = motion.activity {
                    HStack(spacing: 5) {
                        Image(systemName: a.symbol)
                        Text(a.label)
                    }
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text2)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Ink.raised, in: Capsule())
                    .overlay(Capsule().strokeBorder(Ink.hairline))
                }
            }

            HStack(spacing: 20) {
                ZStack {
                    GradientRing(progress: progress, colors: Brand.aqua, lineWidth: 12)
                        .frame(width: 118, height: 118)
                        .animation(.easeOut(duration: 0.8), value: progress)
                    Image(systemName: progress >= 1 ? "trophy.fill" : "shoeprints.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(progress >= 1 ? Ink.gold : Ink.aqua)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(motion.stepsToday.formatted())
                        .font(.headlineLarge)
                        .foregroundStyle(Ink.text)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: motion.stepsToday)
                    Overline("of \(goal.formatted()) steps")
                    HStack(spacing: 16) {
                        metric(distanceString(motion.distanceToday, useKm: store.useKg), "distance")
                        metric("\(motion.floorsToday)", "floors")
                    }
                    .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)

            if !motion.week.isEmpty {
                StepBars(days: motion.week, goal: goal)
                    .padding(.top, 18)
            }
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.titleMedium.monospacedDigit())
                .foregroundStyle(Ink.text)
            Text(label)
                .font(.labelMedium)
                .foregroundStyle(Ink.text3)
        }
    }
}

struct StepBars: View {
    let days: [StepDay]
    let goal: Int

    var body: some View {
        let maxSteps = max(goal, days.map(\.steps).max() ?? 0, 1)
        VStack(spacing: 8) {
            HStack(alignment: .bottom) {
                ForEach(days) { d in
                    let fraction = min(max(CGFloat(d.steps) / CGFloat(maxSteps), 0.06), 1)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(d.steps >= goal
                              ? AnyShapeStyle(LinearGradient(colors: Brand.aqua, startPoint: .top, endPoint: .bottom))
                              : d.steps > 0 ? AnyShapeStyle(Ink.aqua.opacity(0.35)) : AnyShapeStyle(Ink.raised))
                        .frame(width: 22, height: 56 * fraction)
                    if d.id != days.last?.id { Spacer(minLength: 0) }
                }
            }
            .frame(height: 56, alignment: .bottom)
            HStack {
                ForEach(days) { d in
                    let isToday = d.id == days.last?.id
                    Text(d.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 11, weight: isToday ? .bold : .medium))
                        .foregroundStyle(isToday ? Ink.aqua : Ink.text3)
                        .frame(width: 22)
                    if !isToday { Spacer(minLength: 0) }
                }
            }
        }
        .padding(.horizontal, 6)
        .animation(.easeOut(duration: 0.6), value: days.map(\.steps))
    }
}

/// Full-screen live session recorded with the motion sensors.
struct LiveSessionView: View {
    @EnvironmentObject var motion: MotionTracker
    @EnvironmentObject var store: WorkoutStore
    @State private var confirmDiscard = false

    var body: some View {
        if let s = motion.session {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(overline: "Live · sensors", title: s.type.label)

                    PremiumCard(glow: Ink.aqua) {
                        HStack {
                            Overline("Tracking", color: Ink.aqua)
                            Circle().fill(Ink.aqua).frame(width: 7, height: 7)
                            Spacer()
                            if let a = motion.activity {
                                Label(a.label, systemImage: a.symbol)
                                    .font(.labelMedium)
                                    .foregroundStyle(Ink.text2)
                            }
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(durationString(ctx.date.timeIntervalSince(s.start)))
                                .font(.displayLarge)
                                .tracking(-2)
                                .foregroundStyle(Ink.text)
                                .frame(maxWidth: .infinity)
                        }
                        .padding(.vertical, 10)

                        HStack(spacing: 0) {
                            stat(s.steps.formatted(), "steps")
                            stat(distanceString(s.distance, useKm: store.useKg), "distance")
                        }
                        HairlineDivider().padding(.vertical, 14)
                        HStack(spacing: 0) {
                            stat(paceString(s.pace, useKm: store.useKg), store.useKg ? "pace /km" : "pace /mi")
                            stat(s.cadence.map { "\(Int($0 * 60))" } ?? "–", "steps /min")
                        }
                    }

                    GradientButton(title: "Finish & save", symbol: "checkmark", colors: Brand.aqua) {
                        if let done = motion.finishSession() { store.logTracked(done) }
                    }
                    Button("Discard session", role: .destructive) { confirmDiscard = true }
                        .font(.labelLarge)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)

                    Text("Steps and distance come from your iPhone's motion sensors, so keep it in your pocket or hand. Leaving the app is fine; it catches up when you come back.")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)

                    SoundtrackCard(playlist: s.type.playlist, accent: Brand.aqua)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .inkScreen()
            .confirmationDialog("Discard this session?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { motion.discardSession() }
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.headlineSmall)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Overline(label)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shown on Today while a live session is running.
struct LiveSessionBanner: View {
    @EnvironmentObject var motion: MotionTracker
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        if let s = motion.session {
            Button {
                store.selectedTab = 1
            } label: {
                PremiumCard(glow: Ink.aqua, padding: 16) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: s.type.symbol, tint: Ink.aqua, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Overline("Live tracking", color: Ink.aqua)
                            Text("\(s.type.label) · \(s.steps.formatted()) steps")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                        }
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(durationString(ctx.date.timeIntervalSince(s.start)))
                                .font(.titleLarge.monospacedDigit())
                                .foregroundStyle(Ink.text)
                        }
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Ink.text3)
                    }
                }
            }
            .buttonStyle(PressableStyle())
        }
    }
}
