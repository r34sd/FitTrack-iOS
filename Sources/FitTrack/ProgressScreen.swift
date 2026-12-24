import Charts
import SwiftUI

struct ProgressScreen: View {
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        let totalMinutes = store.workouts.reduce(0) { $0 + $1.activeMinutes }
        let totalCalories = store.workouts.reduce(0) { $0 + store.calories(of: $1) }
        let records = store.personalRecords

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(overline: "Profile · stamina · progress", title: "You")
                    .padding(.bottom, 2)

                AboutYouCard()
                StaminaCard()
                AutoTrackingCard()

                Overline("Progress")
                    .padding(.top, 6)

                HStack(spacing: 10) {
                    StatTile(symbol: "figure.mixed.cardio", tint: Ink.ember, value: store.workouts.count, label: "sessions")
                    StatTile(symbol: "clock.fill", tint: Ink.aqua, value: totalMinutes, label: "minutes")
                    StatTile(symbol: "flame.fill", tint: Ink.gold, value: totalCalories, label: "kcal")
                }

                PremiumCard(glow: Ink.ember) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            Overline("Workouts per week")
                            HStack(alignment: .lastTextBaseline, spacing: 4) {
                                Text("\(store.thisWeekCount)")
                                    .font(.headlineLarge)
                                    .foregroundStyle(Ink.text)
                                Text("of \(store.weeklyGoal)")
                                    .font(.titleMedium)
                                    .foregroundStyle(Ink.text2)
                            }
                        }
                        Spacer()
                        Text("Last 8 weeks")
                            .font(.labelMedium)
                            .foregroundStyle(Ink.text2)
                    }
                    Chart {
                        ForEach(store.weeklyStats) { s in
                            BarMark(x: .value("Week", s.weekStart, unit: .weekOfYear),
                                    y: .value("Workouts", s.count))
                                .foregroundStyle(s.count >= store.weeklyGoal
                                                 ? AnyShapeStyle(LinearGradient(colors: Brand.ember, startPoint: .top, endPoint: .bottom))
                                                 : AnyShapeStyle(Ink.ember.opacity(0.38)))
                                .cornerRadius(6)
                        }
                        RuleMark(y: .value("Goal", store.weeklyGoal))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 6]))
                            .foregroundStyle(Color.white.opacity(0.2))
                    }
                    .chartXAxis { axis }
                    .chartYAxis { yAxis }
                    .frame(height: 170)
                    .padding(.top, 18)
                }

                PremiumCard {
                    Overline("Weekly volume · \(store.unit)")
                    Chart(store.weeklyStats) { s in
                        BarMark(x: .value("Week", s.weekStart, unit: .weekOfYear),
                                y: .value("Volume", s.volume))
                            .foregroundStyle(LinearGradient(colors: Brand.aqua, startPoint: .top, endPoint: .bottom))
                            .cornerRadius(6)
                    }
                    .chartXAxis { axis }
                    .chartYAxis { yAxis }
                    .frame(height: 170)
                    .padding(.top, 18)
                }

                GymProgressCard()

                PremiumCard {
                    Overline("Personal records")
                    if records.isEmpty {
                        Text("Track a strength session and tick off sets with a weight to start setting records.")
                            .font(.system(size: 14))
                            .foregroundStyle(Ink.text2)
                            .padding(.top, 12)
                    }
                    ForEach(Array(records.enumerated()), id: \.element.id) { index, pr in
                        if index > 0 { HairlineDivider() }
                        HStack(spacing: 14) {
                            IconBadge(symbol: "medal.fill", tint: Ink.gold, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pr.name)
                                    .font(.titleMedium)
                                    .foregroundStyle(Ink.text)
                                Text(pr.date, format: .dateTime.day().month().year())
                                    .font(.bodySmall)
                                    .foregroundStyle(Ink.text2)
                            }
                            Spacer()
                            Text("\(store.fmt(pr.weight)) \(store.unit)")
                                .font(.titleLarge.monospacedDigit())
                                .foregroundStyle(Ink.gold)
                        }
                        .padding(.vertical, 10)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .inkScreen()
    }

    private var axis: some AxisContent {
        AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                .foregroundStyle(Ink.text3)
        }
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .leading) { _ in
            AxisGridLine().foregroundStyle(Ink.hairline)
            AxisValueLabel().foregroundStyle(Ink.text3)
        }
    }
}
