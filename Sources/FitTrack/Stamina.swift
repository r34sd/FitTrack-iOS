import SwiftUI

/// Stamina and fitness picture worked out from your sessions and profile.
struct StaminaReport {
    var score: Int
    var level: String
    var vo2max: Double?
    var vo2Source: String?
    var vo2Rating: String?
    var weeklyMinutes: Int
    var longestRecent: Int
    var activeDays14: Int
    var acuteLoad: Int
    var chronicLoad: Int
    var readiness: String
    var readinessDetail: String
    var readinessColor: Color
    var weeklyLoads: [Int]     // last 8 weeks, oldest first
}

extension WorkoutStore {
    var stamina: StaminaReport {
        let now = Date()
        let cal = Calendar.current
        func since(_ days: Int) -> [Workout] {
            let from = cal.date(byAdding: .day, value: -days, to: now) ?? now
            return workouts.filter { $0.start >= from }
        }
        func load(_ w: Workout) -> Double { w.kind.met * Double(w.activeMinutes) }

        let last7 = since(7), last14 = since(14), last28 = since(28), last30 = since(30)
        let weeklyMinutes = last7.reduce(0) { $0 + $1.activeMinutes }
        let longest = last30.map(\.activeMinutes).max() ?? 0
        let activeDays = Set(last14.map { cal.startOfDay(for: $0.start) }).count
        let acute = last7.reduce(0) { $0 + load($1) }
        let chronic = last28.reduce(0) { $0 + load($1) } / 4

        // VO2max: a recent stamina test wins; otherwise the best run (Daniels' VDOT formula).
        var vo2: Double?
        var source: String?
        if let test = since(120).first(where: { $0.staminaTestVO2 != nil }), let v = test.staminaTestVO2 {
            vo2 = v
            source = "12-min test, \(test.start.formatted(.dateTime.day().month(.abbreviated)))"
        } else {
            for w in since(60) where w.kind == .running {
                guard let d = w.distanceMeters, d >= 1500, w.activeMinutes >= 8 else { continue }
                let t = Double(w.activeMinutes)
                let v = d / t   // metres per minute
                let vo2Cost = -4.60 + 0.182258 * v + 0.000104 * v * v
                let pct = 0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
                let est = vo2Cost / pct
                if est > (vo2 ?? 0), est.isFinite, est > 15, est < 85 {
                    vo2 = est
                    source = "best run, \(w.start.formatted(.dateTime.day().month(.abbreviated)))"
                }
            }
        }

        // Score out of 100.
        let volume = min(Double(weeklyMinutes) / 150, 1.5) / 1.5 * 35
        let endurance = min(Double(longest) / 60, 1) * 20
        let consistency = min(Double(activeDays) / 10, 1) * 20
        let aerobic: Double
        if let v = vo2 {
            aerobic = min(max((v - 25) / 35, 0), 1) * 25
        } else {
            aerobic = (volume / 35 + consistency / 20) / 2 * 15
        }
        let score = Int((volume + endurance + consistency + aerobic).rounded())
        let level: String
        switch score {
        case ..<30: level = "Building"
        case ..<50: level = "Fair"
        case ..<70: level = "Good"
        case ..<85: level = "Strong"
        default: level = "Elite"
        }

        // Training load balance (acute vs chronic).
        let rd: (String, String, Color)
        if chronic < 1 {
            rd = ("Getting started", "Log a few sessions to see your training balance.", Ink.text2)
        } else {
            let ratio = acute / chronic
            switch ratio {
            case ..<0.8: rd = ("Fresh", "Lighter week than usual. You have room to push.", Ink.aqua)
            case ..<1.3: rd = ("In the zone", "Training at a sustainable level. Keep it up.", Color.green)
            case ..<1.5: rd = ("Pushing hard", "Big jump in training. Sleep and eat well.", Ink.gold)
            default: rd = ("Overreaching", "Much more than usual. Take an easy day to avoid injury.", Ink.ember)
            }
        }
        let (readiness, detail, color) = rd

        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let loads: [Int] = (0..<8).reversed().map { i in
            let ws = cal.date(byAdding: .weekOfYear, value: -i, to: weekStart) ?? weekStart
            let we = cal.date(byAdding: .day, value: 7, to: ws) ?? ws
            return Int(workouts.filter { $0.start >= ws && $0.start < we }.reduce(0) { $0 + load($1) })
        }

        return StaminaReport(score: score, level: level, vo2max: vo2, vo2Source: source,
                             vo2Rating: vo2.map { vo2Rating($0) },
                             weeklyMinutes: weeklyMinutes, longestRecent: longest, activeDays14: activeDays,
                             acuteLoad: Int(acute), chronicLoad: Int(chronic),
                             readiness: readiness, readinessDetail: detail, readinessColor: color,
                             weeklyLoads: loads)
    }

    /// Rough VO2max rating for your age and sex (Cooper Institute norms, simplified).
    func vo2Rating(_ v: Double) -> String {
        let age = Double(profile.age ?? 30)
        var t = [35.0, 40, 45, 50, 55]
        let drop = max(0, age - 25) * 0.32
        t = t.map { $0 - drop - (profile.sex == .female ? 6 : 0) }
        switch v {
        case ..<t[0]: return "Poor"
        case ..<t[1]: return "Fair"
        case ..<t[2]: return "Good"
        case ..<t[3]: return "Excellent"
        default: return "Superior"
        }
    }
}

struct StaminaCard: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var routes: RouteTracker
    @State private var showTestInfo = false

    var body: some View {
        let r = store.stamina
        PremiumCard(glow: Ink.gold) {
            HStack {
                Overline("Stamina", color: Ink.gold)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(r.readinessColor).frame(width: 7, height: 7)
                    Text(r.readiness)
                }
                .font(.labelMedium)
                .foregroundStyle(Ink.text2)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Ink.raised, in: Capsule())
            }

            HStack(spacing: 18) {
                ZStack {
                    GradientRing(progress: Double(r.score) / 100, colors: Brand.gold, lineWidth: 12)
                        .frame(width: 118, height: 118)
                    VStack(spacing: -2) {
                        Text("\(r.score)")
                            .font(.system(size: 40, weight: .light).monospacedDigit())
                            .foregroundStyle(Ink.text)
                        Text(r.level.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(1.4)
                            .foregroundStyle(Ink.gold)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    if let v = r.vo2max {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(String(format: "%.0f", v))
                                    .font(.headlineSmall)
                                    .foregroundStyle(Ink.text)
                                Text("VO₂max")
                                    .font(.labelMedium)
                                    .foregroundStyle(Ink.text2)
                            }
                            Text("\(r.vo2Rating ?? "") · \(r.vo2Source ?? "")")
                                .font(.labelMedium)
                                .foregroundStyle(Ink.text3)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else {
                        Text("Take the 12-min test or log a GPS run to estimate your VO₂max.")
                            .font(.labelMedium)
                            .foregroundStyle(Ink.text2)
                    }
                    Text(r.readinessDetail)
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text2)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)

            // Weekly active minutes vs the WHO-recommended 150.
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Active this week")
                        .font(.labelLarge)
                        .foregroundStyle(Ink.text)
                    Spacer()
                    Text("\(r.weeklyMinutes) / 150 min")
                        .font(.labelMedium.monospacedDigit())
                        .foregroundStyle(Ink.text2)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.raised)
                        Capsule()
                            .fill(LinearGradient(colors: Brand.gold, startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, geo.size.width * min(Double(r.weeklyMinutes) / 150, 1)))
                    }
                }
                .frame(height: 8)
            }
            .padding(.top, 18)

            HStack(spacing: 0) {
                metric("\(r.longestRecent) min", "longest (30 d)")
                metric("\(r.activeDays14)/14", "active days")
                metric(r.acuteLoad.formatted(), "load (7 d)")
            }
            .padding(.top, 16)

            // Training load, last 8 weeks.
            let maxLoad = max(r.weeklyLoads.max() ?? 1, 1)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(r.weeklyLoads.enumerated()), id: \.offset) { i, l in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(i == r.weeklyLoads.count - 1
                              ? AnyShapeStyle(LinearGradient(colors: Brand.gold, startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(Ink.gold.opacity(0.3)))
                        .frame(height: max(4, 40 * CGFloat(l) / CGFloat(maxLoad)))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 40, alignment: .bottom)
            .padding(.top, 14)
            Text("Training load per week (effort × minutes)")
                .font(.labelMedium)
                .foregroundStyle(Ink.text3)
                .padding(.top, 4)

            GradientButton(title: "Take the 12-min stamina test", symbol: "stopwatch", colors: Brand.gold) {
                showTestInfo = true
            }
            .padding(.top, 16)
            .disabled(routes.session != nil)
        }
        .confirmationDialog("12-minute stamina test", isPresented: $showTestInfo, titleVisibility: .visible) {
            Button("Start the test") {
                routes.start(.running, testDuration: 12 * 60)
                store.selectedTab = 2
            }
        } message: {
            Text("Warm up first. Then run (or run/walk) as far as you can in 12 minutes on flat ground outdoors. GPS measures your distance, and FitTrack stops automatically at 12:00 and estimates your VO₂max.")
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.titleMedium.monospacedDigit())
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Overline(label)
        }
        .frame(maxWidth: .infinity)
    }
}
