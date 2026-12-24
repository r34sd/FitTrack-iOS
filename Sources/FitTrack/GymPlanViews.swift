import SwiftUI

/// Shows the next workout of the chosen gym programme and opens the plans.
struct GymPlanCard: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var open = false
    @State private var chosen: GymPlan?

    var body: some View {
        let next = store.gymProgramme.next(history: store.workouts)
        Button {
            Haptics.tap()
            open = true
        } label: {
            PremiumCard(glow: Ink.ember, padding: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(LinearGradient(colors: Brand.ember, startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Overline("Gym plan · next up", color: Ink.ember)
                        Text(next.name)
                            .font(.titleLarge)
                            .foregroundStyle(Ink.text)
                        Text("\(next.items.count) exercises · about \(next.minutes) min")
                            .font(.bodySmall)
                            .foregroundStyle(Ink.text2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Ink.text3)
                }
            }
        }
        .buttonStyle(PressableStyle())
        // Started once the sheet has gone, because starting replaces the screen that shows it.
        .sheet(isPresented: $open, onDismiss: {
            if let plan = chosen { chosen = nil; store.startPlan(plan) }
        }) {
            GymPlanSheet(plan: next) { chosen = $0; open = false }
        }
    }
}

struct GymPlanSheet: View {
    @EnvironmentObject var store: WorkoutStore
    @State var plan: GymPlan
    let onStart: (GymPlan) -> Void

    private let advice = [
        "Warm up for 5 minutes, then do a light set or two of the first exercise.",
        "Pick a weight that leaves you 1 to 3 good reps short of your limit. With two dumbbells, enter the weight of one.",
        "When every set reaches the top of its rep range, add the smallest weight step next time.",
        "Stop if something hurts. If you're new to lifting or have an injury, get a trainer or doctor to check first.",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(overline: "Gym plan", title: plan.name)
                PillPicker(options: GymProgramme.allCases, selection: $store.gymProgramme) { $0.rawValue }
                Text(store.gymProgramme.schedule)
                    .font(.labelLarge.weight(.regular))
                    .foregroundStyle(Ink.text2)
                PillPicker(options: store.gymProgramme.plans, selection: $plan) { $0.short }
                Text("\(plan.focus) · \(plan.sets) sets · about \(plan.minutes) min")
                    .font(.labelLarge)
                    .foregroundStyle(Ink.gold)
                GradientButton(title: "Start \(plan.name)", symbol: "play.fill") { onStart(plan) }
                ForEach(plan.items, id: \.exercise) { row($0) }
                HairlineDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Overline("How to do it")
                    ForEach(advice, id: \.self) {
                        Text($0)
                            .font(.labelLarge.weight(.regular))
                            .foregroundStyle(Ink.text2)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Ink.card.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .onChange(of: store.gymProgramme) { _, programme in plan = programme.next(history: store.workouts) }
    }

    private func row(_ item: PlanItem) -> some View {
        let template = ExerciseTemplate.named(item.exercise)
        return HStack(alignment: .top, spacing: 14) {
            IconBadge(symbol: (template?.muscle ?? .other).symbol, tint: Ink.ember)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.exercise)
                    .font(.titleMedium)
                    .foregroundStyle(Ink.text)
                Text([item.target, template?.equipment.rawValue].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.labelMedium)
                    .foregroundStyle(Ink.gold)
                if let tip = template?.tip {
                    Text(tip)
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                }
            }
        }
    }
}
