import SwiftUI

struct TodayView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var showSettings = false

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<5: return "Late night"
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        let today = store.todayWorkouts
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    ScreenHeader(overline: Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                                 title: greeting)
                    RoundIconButton(symbol: "slider.horizontal.3") { showSettings = true }
                }
                .padding(.bottom, 2)

                if store.active != nil {
                    ActiveSessionBanner()
                }
                LiveSessionBanner()
                RouteSessionBanner()
                ProfilePromptCard()

                GoalHeroCard(minutes: store.todayMinutes, goal: store.dailyGoalMinutes)

                HStack(spacing: 10) {
                    StatTile(symbol: "flame.fill", tint: Ink.ember, value: store.todayCalories, label: "kcal")
                    StatTile(symbol: "dumbbell.fill", tint: Ink.aqua, value: today.count,
                             label: today.count == 1 ? "session" : "sessions")
                    StatTile(symbol: "trophy.fill", tint: Ink.gold, value: store.dayStreak, label: "day streak")
                }

                StepsCard()

                HydrationCard()

                WeekCard(stats: store.dailyStats, goal: store.dailyGoalMinutes)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .inkScreen()
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.card)
        }
    }
}

private func encouragement(_ minutes: Int, _ goal: Int) -> String {
    if goal <= 0 { return "Set a daily goal to start tracking." }
    if minutes == 0 { return "A short session is all it takes to begin." }
    if minutes < goal / 2 { return "Strong start. Keep the momentum." }
    if minutes < goal { return "Only \(goal - minutes) min left to close your ring." }
    return "Ring closed. Outstanding work today."
}

struct ActiveSessionBanner: View {
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        Button {
            store.selectedTab = 1
        } label: {
            PremiumCard(glow: Ink.aqua, padding: 16) {
                HStack(spacing: 14) {
                    IconBadge(symbol: "dumbbell.fill", tint: Ink.aqua, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Overline("In progress", color: Ink.aqua)
                        Text(store.active?.name ?? "Strength session")
                            .font(.titleMedium)
                            .foregroundStyle(Ink.text)
                    }
                    Spacer()
                    if let start = store.active?.start {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(durationString(ctx.date.timeIntervalSince(start)))
                                .font(.titleLarge.monospacedDigit())
                                .foregroundStyle(Ink.text)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Ink.text3)
                }
            }
        }
        .buttonStyle(PressableStyle())
    }
}

struct GoalHeroCard: View {
    @EnvironmentObject var store: WorkoutStore
    let minutes: Int
    let goal: Int
    @State private var appeared = false

    var body: some View {
        let reached = goal > 0 && minutes >= goal
        let percent = goal > 0 ? minutes * 100 / goal : 0
        let progress = goal > 0 ? min(Double(minutes) / Double(goal), 1) : 0

        PremiumCard(glow: Ink.ember) {
            HStack {
                Overline("Daily goal", color: Ink.ember)
                Spacer()
                Text("\(percent)%")
                    .font(.labelLarge.monospacedDigit())
                    .foregroundStyle(Ink.text2)
            }

            ZStack {
                GradientRing(progress: appeared ? progress : 0, colors: Brand.ember, lineWidth: 16)
                    .frame(width: 212, height: 212)
                VStack(spacing: 0) {
                    if reached {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Ink.gold)
                    }
                    Text("\(minutes)")
                        .font(.displayLarge)
                        .tracking(-2)
                        .foregroundStyle(Ink.text)
                        .contentTransition(.numericText())
                    Overline("of \(goal) min")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)

            Text(encouragement(minutes, goal))
                .font(.bodyLarge)
                .foregroundStyle(Ink.text2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            if !reached {
                GradientButton(title: "Log workout", symbol: "plus") {
                    store.selectedTab = 1
                }
                .padding(.top, 18)
            }
        }
        .animation(.easeOut(duration: 0.9), value: minutes)
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) { appeared = true }
        }
    }
}

struct StatTile: View {
    let symbol: String
    let tint: Color
    let value: Int
    let label: String

    var body: some View {
        PremiumCard(padding: 16, radius: 24) {
            IconBadge(symbol: symbol, tint: tint, size: 34)
            Text("\(value)")
                .font(.headlineSmall)
                .foregroundStyle(Ink.text)
                .contentTransition(.numericText())
                .padding(.top, 14)
            Text(label)
                .font(.labelMedium)
                .foregroundStyle(Ink.text2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 2)
        }
        .animation(.easeOut(duration: 0.7), value: value)
    }
}

struct HydrationCard: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var reminders: WaterReminders
    @State private var showReminders = false

    private var reminderInterval: String {
        let m = reminders.intervalMinutes
        return m % 60 == 0 ? "\(m / 60) h" : String(format: "%.1f h", Double(m) / 60)
    }

    private func hour(_ h: Int) -> String {
        (Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date())
            .formatted(.dateTime.hour())
    }

    var body: some View {
        let glasses = store.waterGlasses
        let goal = store.waterGoal
        PremiumCard {
            HStack(spacing: 14) {
                IconBadge(symbol: "drop.fill", tint: Ink.aqua)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hydration")
                        .font(.titleMedium)
                        .foregroundStyle(Ink.text)
                    Text(glasses >= goal ? "Target reached · \(glasses) glasses" : "\(glasses) of \(goal) glasses")
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                        .contentTransition(.numericText())
                }
                Spacer()
                RoundIconButton(symbol: "minus", size: 40, enabled: glasses > 0) { store.changeWater(-1) }
                RoundIconButton(symbol: "plus", size: 40) { store.changeWater(1) }
            }

            HStack(spacing: 6) {
                ForEach(0..<goal, id: \.self) { i in
                    let filled = i < glasses
                    Button {
                        Haptics.tick()
                        // Tap to fill up to this glass; tap the last full one to empty it.
                        let target = glasses == i + 1 ? i : i + 1
                        store.changeWater(target - glasses)
                    } label: {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(filled
                                  ? AnyShapeStyle(LinearGradient(colors: Brand.aqua, startPoint: .top, endPoint: .bottom))
                                  : AnyShapeStyle(Ink.raised))
                            .frame(height: 34)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Glass \(i + 1), \(filled ? "full" : "empty")")
                }
            }
            .padding(.top, 18)

            Button {
                Haptics.tap()
                showReminders = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: reminders.enabled ? "bell.badge.fill" : "bell.slash")
                        .foregroundStyle(reminders.enabled ? Ink.aqua : Ink.text3)
                    Text(reminders.enabled
                         ? "Reminders every \(reminderInterval) · \(hour(reminders.startHour))–\(hour(reminders.endHour))"
                         : "Turn on reminders to drink water")
                        .foregroundStyle(reminders.enabled ? Ink.text2 : Ink.text)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Ink.text3)
                }
                .font(.labelMedium)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Ink.raised, in: Capsule())
                .overlay(Capsule().strokeBorder(Ink.hairline))
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 14)
        }
        .sheet(isPresented: $showReminders) {
            WaterReminderSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.card)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: glasses)
    }
}

struct WeekCard: View {
    let stats: [DayStat]
    let goal: Int
    @State private var appeared = false

    var body: some View {
        let maxMinutes = max(goal, stats.map(\.minutes).max() ?? 0, 1)
        let total = stats.reduce(0) { $0 + $1.minutes }
        let activeDays = stats.filter { $0.minutes > 0 }.count
        let chartHeight: CGFloat = 120

        PremiumCard {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Overline("This week")
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(total)")
                            .font(.headlineLarge)
                            .foregroundStyle(Ink.text)
                        Text("min")
                            .font(.titleMedium)
                            .foregroundStyle(Ink.text2)
                    }
                }
                Spacer()
                Text("\(activeDays) / 7 active days")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text2)
            }

            ZStack(alignment: .bottom) {
                if goal > 0 {
                    GeometryReader { geo in
                        let y = geo.size.height * (1 - CGFloat(goal) / CGFloat(maxMinutes))
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        .stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                    }
                }
                HStack(alignment: .bottom) {
                    ForEach(stats) { stat in
                        let metGoal = goal > 0 && stat.minutes >= goal
                        let fraction = min(max(CGFloat(stat.minutes) / CGFloat(maxMinutes), 0.05), 1)
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(metGoal
                                  ? AnyShapeStyle(LinearGradient(colors: Brand.ember, startPoint: .top, endPoint: .bottom))
                                  : stat.minutes > 0 ? AnyShapeStyle(Ink.ember.opacity(0.38)) : AnyShapeStyle(Ink.raised))
                            .frame(width: 26, height: chartHeight * (appeared ? fraction : 0.05))
                        if stat.id != stats.last?.id { Spacer(minLength: 0) }
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(height: chartHeight)
            .padding(.top, 22)

            HStack {
                ForEach(stats) { stat in
                    let isToday = stat.id == stats.last?.id
                    Text(stat.day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 12, weight: isToday ? .bold : .medium))
                        .foregroundStyle(isToday ? Ink.ember : Ink.text3)
                        .frame(width: 26)
                    if !isToday { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 10)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { appeared = true } }
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var goal = ""
    @State private var weeklyGoal = 4
    @State private var restSeconds = 90
    @State private var useKg = true
    @State private var stepGoal = 10_000

    private var weightValue: Double? {
        guard let v = Double(weight.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let kg = useKg ? v : v / 2.20462
        return (20...400).contains(kg) ? kg : nil
    }

    private var goalValue: Int? {
        guard let g = Int(goal), (1...600).contains(g) else { return nil }
        return g
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(overline: "Preferences", title: "Settings")
                    .padding(.top, 24)

                VStack(alignment: .leading, spacing: 10) {
                    Overline("Units")
                    PillPicker(options: [true, false], selection: Binding(get: { useKg }, set: { newValue in
                        if let v = Double(weight.replacingOccurrences(of: ",", with: ".")), newValue != useKg {
                            let converted = newValue ? v / 2.20462 : v * 2.20462
                            weight = String(format: "%.1f", converted)
                        }
                        useKg = newValue
                    }), height: 38) { $0 ? "Kilograms" : "Pounds" }
                }

                field(title: "Body weight (\(useKg ? "kg" : "lb"))",
                      text: $weight,
                      hint: weightValue == nil ? "Enter a valid weight" : "Used to estimate calories burned",
                      error: weightValue == nil,
                      keyboard: .decimalPad)

                VStack(alignment: .leading, spacing: 10) {
                    Overline("Daily goal · minutes")
                    ChipRow(values: [15, 30, 45, 60], selected: goalValue, height: 44) { goal = "\($0)" }
                    field(title: "Custom goal", text: $goal,
                          hint: goalValue == nil ? "Enter 1–600 minutes" : nil,
                          error: goalValue == nil, keyboard: .numberPad)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Overline("Daily steps goal · thousands")
                    ChipRow(values: [6, 8, 10, 12, 15], selected: stepGoal / 1000, height: 44) { stepGoal = $0 * 1000 }
                }

                PremiumCard(padding: 16, radius: 20) {
                    stepperRow("Weekly goal", value: "\(weeklyGoal) workouts",
                               minus: { weeklyGoal = max(1, weeklyGoal - 1) },
                               plus: { weeklyGoal = min(14, weeklyGoal + 1) })
                    HairlineDivider()
                    stepperRow("Rest timer", value: "\(restSeconds)s",
                               minus: { restSeconds = max(15, restSeconds - 15) },
                               plus: { restSeconds = min(300, restSeconds + 15) })
                }

                GradientButton(title: "Save changes", enabled: weightValue != nil && goalValue != nil) {
                    guard let w = weightValue, let g = goalValue else { return }
                    store.weightKg = w
                    store.dailyGoalMinutes = g
                    store.weeklyGoal = weeklyGoal
                    store.restSeconds = restSeconds
                    store.useKg = useKg
                    store.stepGoal = stepGoal
                    dismiss()
                }

                VStack(spacing: 2) {
                    Text("FitTrack")
                        .font(.labelLarge)
                        .foregroundStyle(Ink.text2)
                    Text("Developed by SA Brothers")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text3)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            useKg = store.useKg
            let shown = store.useKg ? store.weightKg : store.weightKg * 2.20462
            weight = String(format: "%.1f", shown)
            goal = "\(store.dailyGoalMinutes)"
            weeklyGoal = store.weeklyGoal
            restSeconds = store.restSeconds
            stepGoal = store.stepGoal
        }
    }

    private func field(title: String, text: Binding<String>, hint: String?, error: Bool,
                       keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.labelMedium)
                .foregroundStyle(error ? Color.red : Ink.text2)
            TextField("", text: text)
                .keyboardType(keyboard)
                .font(.bodyLarge)
                .foregroundStyle(Ink.text)
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Ink.bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(error ? Color.red.opacity(0.7) : Ink.high, lineWidth: 1))
            if let hint {
                Text(hint)
                    .font(.labelMedium)
                    .foregroundStyle(error ? Color.red : Ink.text3)
            }
        }
    }

    private func stepperRow(_ label: String, value: String, minus: @escaping () -> Void,
                            plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
                .font(.titleMedium)
                .foregroundStyle(Ink.text)
            Spacer()
            RoundIconButton(symbol: "minus", size: 38, action: minus)
            Text(value)
                .font(.labelLarge.monospacedDigit())
                .foregroundStyle(Ink.text)
                .frame(width: 96)
            RoundIconButton(symbol: "plus", size: 38, action: plus)
        }
        .padding(.vertical, 8)
    }
}
