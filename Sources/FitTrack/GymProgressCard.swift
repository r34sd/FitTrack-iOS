import Charts
import SwiftUI

/// How one exercise has gone over its latest sessions.
struct GymProgressCard: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var chosen: String?
    @State private var wanted = GymMetric.estMax
    @State private var touched: Date?
    @State private var table = false

    var body: some View {
        let all = ExerciseProgress.all(store.workouts)
        PremiumCard(glow: Ink.ember) {
            Overline("Gym progress", color: Ink.ember)
            if let ex = all.first(where: { $0.name == chosen }) ?? all.first {
                picker(all, ex)
                let metric = ex.metrics.contains(wanted) ? wanted : ex.metrics[0]
                if ex.metrics.count > 1 {
                    PillPicker(options: ex.metrics, selection: Binding(get: { metric }, set: { wanted = $0 })) { $0.rawValue }
                        .padding(.top, 4)
                }
                progress(ex.points(metric), metric)
            } else {
                Text("Finish a strength session with sets ticked off, and each exercise gets a chart here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Ink.text2)
                    .padding(.top, 12)
            }
        }
    }

    private func picker(_ all: [ExerciseProgress], _ ex: ExerciseProgress) -> some View {
        Menu {
            Picker("Exercise", selection: Binding(get: { ex.name }, set: { chosen = $0; touched = nil })) {
                ForEach(all, id: \.name) { Label($0.name, systemImage: $0.muscle.symbol).tag($0.name) }
            }
        } label: {
            HStack(spacing: 8) {
                Text(ex.name)
                    .font(.titleLarge)
                    .foregroundStyle(Ink.text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("Change").font(.labelLarge)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Ink.text2)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func progress(_ points: [ExerciseSession], _ metric: GymMetric) -> some View {
        let first = points[0]
        let shown = touched.flatMap { t in
            points.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) }
        } ?? points[points.count - 1]

        Text(text(shown.value(metric), metric))
            .font(.headlineLarge)
            .foregroundStyle(Ink.text)
            .padding(.top, 14)
        Text(caption(shown, first, points.count, metric))
            .font(.system(size: 14))
            .foregroundStyle(Ink.text2)
            .padding(.top, 2)

        if points.count > 1 {
            chart(points, shown, metric)
        } else {
            Text("Do this exercise once more to see a line.")
                .font(.bodySmall)
                .foregroundStyle(Ink.text2)
                .padding(.top, 12)
        }
        Text(metric.detail)
            .font(.labelMedium)
            .foregroundStyle(Ink.text2)
            .padding(.top, 12)

        Button {
            withAnimation(.snappy) { table.toggle() }
        } label: {
            HStack {
                Text(table ? "Hide sessions" : "Show sessions")
                    .font(.labelLarge)
                    .foregroundStyle(Ink.text)
                Spacer()
                Image(systemName: table ? "chevron.up" : "chevron.down")
                    .foregroundStyle(Ink.text3)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if table {
            ForEach(points.reversed()) { s in
                if s.id != points.last?.id { HairlineDivider() }
                HStack(spacing: 12) {
                    Text(day(s.date)).foregroundStyle(Ink.text2)
                    Spacer(minLength: 0)
                    Text("best \(setText(s.best))").foregroundStyle(Ink.text2)
                    Text(text(s.value(metric), metric)).foregroundStyle(Ink.text)
                }
                .font(.system(size: 14).monospacedDigit())
                .padding(.vertical, 9)
            }
        }
    }

    private func chart(_ points: [ExerciseSession], _ shown: ExerciseSession, _ metric: GymMetric) -> some View {
        let scale = AxisScale(points.map { $0.value(metric) }, minStep: metric == .reps ? 1 : 0.5)
        let from = points[0].date
        let to = points[points.count - 1].date
        return Chart {
            if touched != nil {
                RuleMark(x: .value("Date", shown.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Ink.text3)
                    .accessibilityHidden(true)
            }
            ForEach(points) { s in
                LineMark(x: .value("Date", s.date), y: .value(metric.rawValue, s.value(metric)))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Ink.ember)
                    .accessibilityLabel(day(s.date))
                    .accessibilityValue(text(s.value(metric), metric))
            }
            // Only the session being read gets a marker; a dot on all of them would hide the line.
            PointMark(x: .value("Date", shown.date), y: .value(metric.rawValue, shown.value(metric)))
                .symbol {
                    Circle().fill(Ink.ember).frame(width: 10, height: 10)
                        .padding(2).background(Ink.card, in: Circle())
                }
                .accessibilityHidden(true)
        }
        .chartXSelection(value: $touched)
        .chartXScale(domain: from...max(to, from.addingTimeInterval(1)), range: .plotDimension(padding: 8))
        .chartYScale(domain: scale.bottom...scale.top)
        .chartXAxis {
            AxisMarks(values: [from]) { _ in
                AxisValueLabel(anchor: .topLeading) { Text(day(from)).foregroundStyle(Ink.text2) }
            }
            if day(from) != day(to) {
                AxisMarks(values: [to]) { _ in
                    AxisValueLabel(anchor: .topTrailing) { Text(day(to)).foregroundStyle(Ink.text2) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: scale.ticks) { mark in
                AxisGridLine().foregroundStyle(Ink.hairline)
                AxisValueLabel {
                    if let v = mark.as(Double.self) { Text(store.fmt(v)).foregroundStyle(Ink.text2) }
                }
            }
        }
        .frame(height: 180)
        .padding(.top, 16)
    }

    private func caption(_ shown: ExerciseSession, _ first: ExerciseSession, _ count: Int, _ metric: GymMetric) -> String {
        if shown.id == first.id { return day(shown.date) + (count > 1 ? "  ·  first of \(count) sessions shown" : "") }
        let change = shown.value(metric) - first.value(metric)
        if abs(change) < 0.05 { return "\(day(shown.date))  ·  same as \(day(first.date))" }
        return "\(day(shown.date))  ·  \(change > 0 ? "up" : "down") \(text(abs(change), metric)) since \(day(first.date))"
    }

    private func text(_ v: Double, _ metric: GymMetric) -> String {
        "\(store.fmt(v)) \(metric == .reps ? (v == 1 ? "rep" : "reps") : store.unit)"
    }

    private func setText(_ s: SetEntry) -> String {
        s.weight > 0 ? "\(store.fmt(s.weight)) \(store.unit) × \(s.reps)" : "\(s.reps) \(s.reps == 1 ? "rep" : "reps")"
    }

    private func day(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
            ? date.formatted(style) : date.formatted(style.year())
    }
}
