import SwiftUI

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male = "Male", female = "Female", other = "Other"
    var id: String { rawValue }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable {
    case sedentary, light, moderate, very
    var id: String { rawValue }

    var label: String {
        switch self {
        case .sedentary: return "Mostly sitting"
        case .light: return "Lightly active"
        case .moderate: return "Active"
        case .very: return "Very active"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: return "Desk job, little exercise"
        case .light: return "Exercise 1–3 days a week"
        case .moderate: return "Exercise 3–5 days a week"
        case .very: return "Hard exercise 6–7 days a week"
        }
    }

    /// Multiplier from basal to total daily energy use.
    var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .very: return 1.725
        }
    }
}

struct UserProfile: Codable, Equatable {
    var name: String = ""
    var birthYear: Int? = nil
    var sex: Sex? = nil
    var heightCm: Double? = nil
    var restingHR: Int? = nil
    var activityLevel: ActivityLevel = .light

    var age: Int? { birthYear.map { Calendar.current.component(.year, from: Date()) - $0 } }
    var isComplete: Bool { birthYear != nil && sex != nil && heightCm != nil }
}

struct HeartZone: Identifiable {
    let number: Int
    let name: String
    let purpose: String
    let low: Int
    let high: Int
    let color: Color
    var id: Int { number }
}

/// Everything FitTrack can work out about you from your profile.
extension WorkoutStore {
    var bmi: Double? {
        guard let h = profile.heightCm, h > 0 else { return nil }
        let m = h / 100
        return weightKg / (m * m)
    }

    var bmiCategory: (String, Color)? {
        guard let b = bmi else { return nil }
        switch b {
        case ..<18.5: return ("Underweight", Ink.aqua)
        case ..<25: return ("Healthy", Color.green)
        case ..<30: return ("Overweight", Ink.gold)
        default: return ("Obese", Ink.ember)
        }
    }

    var healthyWeightRange: ClosedRange<Double>? {
        guard let h = profile.heightCm, h > 0 else { return nil }
        let m2 = (h / 100) * (h / 100)
        return (18.5 * m2)...(24.9 * m2)
    }

    /// Basal metabolic rate (Mifflin–St Jeor), kcal/day.
    var bmr: Double? {
        guard let h = profile.heightCm, let age = profile.age else { return nil }
        let base = 10 * weightKg + 6.25 * h - 5 * Double(age)
        switch profile.sex {
        case .male?: return base + 5
        case .female?: return base - 161
        default: return base - 78
        }
    }

    /// Calories to keep your current weight, kcal/day.
    var dailyCalories: Int? { bmr.map { Int(($0 * profile.activityLevel.factor).rounded()) } }

    /// Protein to support training, grams/day.
    var proteinRange: ClosedRange<Int> {
        let low = profile.activityLevel == .sedentary ? 0.8 : 1.2
        let high = profile.activityLevel == .very ? 2.0 : 1.6
        return Int(weightKg * low)...Int(weightKg * high)
    }

    /// About 35 ml per kg of body weight, plus a glass per 30 minutes of exercise today.
    var waterLitres: Double { weightKg * 0.035 + Double(todayMinutes / 30) * 0.25 }

    /// Today's water goal in 250 ml glasses.
    var waterGoal: Int { min(16, max(6, Int((waterLitres / 0.25).rounded()))) }

    var maxHeartRate: Int? { profile.age.map { Int((208 - 0.7 * Double($0)).rounded()) } }

    /// Heart-rate zones (Karvonen when resting HR is known, otherwise % of max).
    var heartZones: [HeartZone] {
        guard let max = maxHeartRate else { return [] }
        let rest = profile.restingHR
        func bpm(_ pct: Double) -> Int {
            if let r = rest { return Int((Double(r) + Double(max - r) * pct).rounded()) }
            return Int((Double(max) * pct).rounded())
        }
        return [
            HeartZone(number: 1, name: "Recovery", purpose: "Warm-ups, easy walks", low: bpm(0.5), high: bpm(0.6), color: Color(hex: 0x8E8E9A)),
            HeartZone(number: 2, name: "Endurance", purpose: "Fat burn, long easy cardio", low: bpm(0.6), high: bpm(0.7), color: Ink.aqua),
            HeartZone(number: 3, name: "Aerobic", purpose: "Builds stamina", low: bpm(0.7), high: bpm(0.8), color: Color.green),
            HeartZone(number: 4, name: "Threshold", purpose: "Tempo runs, harder efforts", low: bpm(0.8), high: bpm(0.9), color: Ink.gold),
            HeartZone(number: 5, name: "Maximum", purpose: "Short sprints only", low: bpm(0.9), high: max, color: Ink.ember),
        ]
    }

    var sleepRecommendation: String {
        guard let age = profile.age else { return "7–9 h" }
        switch age {
        case ..<14: return "9–11 h"
        case ..<18: return "8–10 h"
        case ..<65: return "7–9 h"
        default: return "7–8 h"
        }
    }

    func heightText(_ cm: Double) -> String {
        if useKg { return "\(Int(cm.rounded())) cm" }
        let inches = Int((cm / 2.54).rounded())
        return "\(inches / 12)′ \(inches % 12)″"
    }

    func weightText(_ kg: Double) -> String {
        useKg ? "\(fmt(kg)) kg" : "\(Int((kg * 2.20462).rounded())) lb"
    }
}

// MARK: - Views

struct AboutYouCard: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var editing = false
    @State private var showZones = false

    var body: some View {
        let p = store.profile
        PremiumCard(glow: Ink.ember) {
            HStack(spacing: 14) {
                Text(initials(p.name))
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(LinearGradient(colors: Brand.ember, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Overline("About you", color: Ink.ember)
                    Text(p.name.isEmpty ? "Your profile" : p.name)
                        .font(.titleLarge)
                        .foregroundStyle(Ink.text)
                    Text(summary(p))
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                RoundIconButton(symbol: "pencil", size: 38) { editing = true }
            }

            if !p.isComplete {
                Text("Add your age, sex and height so FitTrack can work out your calories, water, heart-rate zones and stamina rating.")
                    .font(.bodySmall)
                    .foregroundStyle(Ink.text2)
                    .padding(.top, 14)
                GradientButton(title: "Complete your profile", symbol: "person.crop.circle.badge.plus") { editing = true }
                    .padding(.top, 12)
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
                LazyVGrid(columns: columns, spacing: 10) {
                    if let b = store.bmi, let cat = store.bmiCategory {
                        tile("BMI", String(format: "%.1f", b), cat.0, cat.1)
                    }
                    if let range = store.healthyWeightRange {
                        tile("Healthy weight", "\(Int(store.useKg ? range.lowerBound : range.lowerBound * 2.20462))–\(Int(store.useKg ? range.upperBound : range.upperBound * 2.20462))",
                             store.useKg ? "kg for your height" : "lb for your height", Color.green)
                    }
                    if let kcal = store.dailyCalories {
                        tile("Daily calories", kcal.formatted(), "to maintain weight", Ink.ember)
                    }
                    if let bmr = store.bmr {
                        tile("Resting burn", Int(bmr).formatted(), "kcal/day at rest", Ink.gold)
                    }
                    tile("Water", String(format: "%.1f L", store.waterLitres), "\(store.waterGoal) glasses today", Ink.aqua)
                    tile("Protein", "\(store.proteinRange.lowerBound)–\(store.proteinRange.upperBound) g", "per day", Ink.gold)
                    if let max = store.maxHeartRate {
                        tile("Max heart rate", "\(max)", "bpm (estimated)", Ink.ember)
                    }
                    tile("Sleep", store.sleepRecommendation, "per night", Color(hex: 0x9B8CFF))
                }
                .padding(.top, 16)

                if !store.heartZones.isEmpty {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { showZones.toggle() }
                    } label: {
                        HStack {
                            Image(systemName: "heart.fill").foregroundStyle(Ink.ember)
                            Text("Heart-rate zones")
                                .font(.labelLarge)
                                .foregroundStyle(Ink.text)
                            Spacer()
                            Image(systemName: showZones ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Ink.text3)
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)

                    if showZones {
                        VStack(spacing: 0) {
                            ForEach(store.heartZones) { z in
                                if z.number > 1 { HairlineDivider() }
                                HStack(spacing: 12) {
                                    Text("Z\(z.number)")
                                        .font(.labelLarge)
                                        .foregroundStyle(Ink.bg)
                                        .frame(width: 34, height: 26)
                                        .background(z.color, in: Capsule())
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(z.name)
                                            .font(.titleMedium)
                                            .foregroundStyle(Ink.text)
                                        Text(z.purpose)
                                            .font(.labelMedium)
                                            .foregroundStyle(Ink.text2)
                                    }
                                    Spacer()
                                    Text("\(z.low)–\(z.high)")
                                        .font(.titleMedium.monospacedDigit())
                                        .foregroundStyle(Ink.text)
                                    Text("bpm")
                                        .font(.labelMedium)
                                        .foregroundStyle(Ink.text3)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                        if store.profile.restingHR == nil {
                            Text("Add your resting heart rate in your profile for more accurate zones.")
                                .font(.labelMedium)
                                .foregroundStyle(Ink.text3)
                                .padding(.top, 4)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            ProfileSheet()
                .presentationDragIndicator(.visible)
                .presentationBackground(Ink.card)
        }
    }

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return parts.isEmpty ? "🏃" : String(parts).uppercased()
    }

    private func summary(_ p: UserProfile) -> String {
        var bits: [String] = []
        if let age = p.age { bits.append("\(age) yrs") }
        if let sex = p.sex, sex != .other { bits.append(sex.rawValue) }
        if let h = p.heightCm { bits.append(store.heightText(h)) }
        bits.append(store.weightText(store.weightKg))
        return bits.joined(separator: " · ")
    }

    private func tile(_ title: String, _ value: String, _ caption: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Overline(title, color: tint)
            Text(value)
                .font(.titleLarge.monospacedDigit())
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.labelMedium)
                .foregroundStyle(Ink.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Ink.hairline))
    }
}

/// Prompt on Today until the profile is filled in.
struct ProfilePromptCard: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var editing = false

    var body: some View {
        if !store.profile.isComplete {
            Button { editing = true } label: {
                PremiumCard(glow: Ink.gold, padding: 16) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "person.crop.circle.badge.plus", tint: Ink.gold, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tell FitTrack about you")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                            Text("Get your calorie needs, water target, heart zones and stamina rating.")
                                .font(.bodySmall)
                                .foregroundStyle(Ink.text2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Ink.text3)
                    }
                }
            }
            .buttonStyle(PressableStyle())
            .sheet(isPresented: $editing) {
                ProfileSheet()
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Ink.card)
            }
        }
    }
}

struct ProfileSheet: View {
    @EnvironmentObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var p = UserProfile()
    @State private var age = 30
    @State private var heightCm: Double = 170
    @State private var weightKg: Double = 70
    @State private var knowsRestingHR = false
    @State private var restingHR = 65

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(overline: "About you", title: "Your profile")
                    .padding(.top, 24)

                VStack(alignment: .leading, spacing: 6) {
                    Overline("Name (optional)")
                    TextField("", text: $p.name, prompt: Text("Your name").foregroundStyle(Ink.text3))
                        .font(.bodyLarge)
                        .foregroundStyle(Ink.text)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(Ink.bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.high))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Overline("Sex")
                    PillPicker(options: Sex.allCases,
                               selection: Binding(get: { p.sex ?? .other }, set: { p.sex = $0 }),
                               height: 38) { $0.rawValue }
                    Text("Used for calorie and fitness-rating formulas.")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text3)
                }

                PremiumCard(padding: 16, radius: 20) {
                    stepper("Age", "\(age) yrs", minus: { age = max(10, age - 1) }, plus: { age = min(100, age + 1) })
                    HairlineDivider()
                    stepper("Height", store.heightText(heightCm),
                            minus: { heightCm = max(100, heightCm - (store.useKg ? 1 : 2.54)) },
                            plus: { heightCm = min(230, heightCm + (store.useKg ? 1 : 2.54)) })
                    HairlineDivider()
                    stepper("Weight", store.weightText(weightKg),
                            minus: { weightKg = max(25, weightKg - (store.useKg ? 0.5 : 0.453592)) },
                            plus: { weightKg = min(300, weightKg + (store.useKg ? 0.5 : 0.453592)) })
                }

                VStack(alignment: .leading, spacing: 8) {
                    Overline("How active are you?")
                    ForEach(ActivityLevel.allCases) { level in
                        let on = p.activityLevel == level
                        Button {
                            Haptics.tick()
                            p.activityLevel = level
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(level.label)
                                        .font(.titleMedium)
                                        .foregroundStyle(Ink.text)
                                    Text(level.detail)
                                        .font(.labelMedium)
                                        .foregroundStyle(Ink.text2)
                                }
                                Spacer()
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(on ? Ink.ember : Ink.text3)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(on ? Ink.ember.opacity(0.1) : Ink.raised,
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(on ? Ink.ember.opacity(0.6) : Ink.hairline))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }

                PremiumCard(padding: 16, radius: 20) {
                    Toggle(isOn: $knowsRestingHR) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Resting heart rate")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                            Text("Measure for 1 minute after waking up. Optional.")
                                .font(.labelMedium)
                                .foregroundStyle(Ink.text2)
                        }
                    }
                    .tint(Ink.ember)
                    if knowsRestingHR {
                        HairlineDivider().padding(.vertical, 8)
                        stepper("Resting", "\(restingHR) bpm",
                                minus: { restingHR = max(35, restingHR - 1) },
                                plus: { restingHR = min(110, restingHR + 1) })
                    }
                }

                GradientButton(title: "Save profile", symbol: "checkmark") {
                    p.birthYear = Calendar.current.component(.year, from: Date()) - age
                    if p.sex == nil { p.sex = .other }
                    p.heightCm = heightCm
                    p.restingHR = knowsRestingHR ? restingHR : nil
                    store.profile = p
                    store.weightKg = weightKg
                    dismiss()
                }

                Text("Your profile stays on this iPhone. Numbers are estimates from standard formulas (Mifflin–St Jeor, Tanaka, Karvonen) and aren't medical advice.")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text3)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            p = store.profile
            age = store.profile.age ?? 30
            heightCm = store.profile.heightCm ?? 170
            weightKg = store.weightKg
            knowsRestingHR = store.profile.restingHR != nil
            restingHR = store.profile.restingHR ?? 65
        }
    }

    private func stepper(_ label: String, _ value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
                .font(.titleMedium)
                .foregroundStyle(Ink.text)
            Spacer()
            RoundIconButton(symbol: "minus", size: 38, action: minus)
            Text(value)
                .font(.labelLarge.monospacedDigit())
                .foregroundStyle(Ink.text)
                .frame(width: 86)
            RoundIconButton(symbol: "plus", size: 38, action: plus)
        }
        .padding(.vertical, 8)
    }
}
