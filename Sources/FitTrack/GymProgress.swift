import Foundation

// Progress per exercise, the same as the Android app's GymProgress.kt.

/// What a progress chart can show for an exercise. Each has its own chart, never two scales on one.
enum GymMetric: String, CaseIterable {
    case estMax = "Est. max"
    case weight = "Weight"
    case volume = "Volume"
    case reps = "Reps"

    var detail: String {
        switch self {
        case .estMax: return "Roughly the most you could lift once, worked out from your best set. It rises when you add weight or reps."
        case .weight: return "Your heaviest set in each session."
        case .volume: return "Weight × reps, added up over all sets in each session."
        case .reps: return "Your most reps in one set in each session."
        }
    }
}

extension SetEntry {
    /// Epley's formula.
    var estimatedMax: Double { reps <= 1 ? weight * Double(reps) : weight * (1 + Double(reps) / 30) }
}

/// One workout's ticked-off sets of an exercise.
struct ExerciseSession: Identifiable {
    let id = UUID()
    let date: Date
    let sets: [SetEntry]

    /// The set with the highest estimated max or, without weights, the most reps.
    var best: SetEntry { sets.max { ($0.estimatedMax, $0.reps) < ($1.estimatedMax, $1.reps) }! }

    /// Zero means there is nothing to plot.
    func value(_ m: GymMetric) -> Double {
        switch m {
        case .estMax: return sets.map(\.estimatedMax).max() ?? 0
        case .weight: return sets.map(\.weight).max() ?? 0
        case .volume: return sets.reduce(0) { $0 + $1.weight * Double($1.reps) }
        case .reps: return Double(sets.map(\.reps).max() ?? 0)
        }
    }
}

/// `sessions` are oldest first and never empty.
struct ExerciseProgress {
    let name: String
    let muscle: MuscleGroup
    let sessions: [ExerciseSession]

    /// Bodyweight moves are measured in reps, since the weight entered is only what was added.
    var metrics: [GymMetric] {
        if !sessions.contains(where: { $0.value(.weight) > 0 }) { return [.reps] }
        return ExerciseTemplate.named(name)?.equipment == .bodyweight ? [.reps, .weight] : [.estMax, .weight, .volume]
    }

    /// The latest sessions that have a value to show.
    func points(_ m: GymMetric, limit: Int = 20) -> [ExerciseSession] {
        Array(sessions.filter { $0.value(m) > 0 }.suffix(limit))
    }

    /// Every strength exercise done, the most recent first.
    static func all(_ workouts: [Workout]) -> [ExerciseProgress] {
        var order: [String] = []
        var found: [String: (muscle: MuscleGroup, sessions: [ExerciseSession])] = [:]
        for w in workouts.sorted(by: { $0.start > $1.start }) {
            var sets: [String: [SetEntry]] = [:]
            for e in w.exercises where e.muscle != .cardio {
                let done = e.sets.filter { $0.done && $0.reps > 0 }
                if done.isEmpty { continue }
                if found[e.name] == nil { order.append(e.name); found[e.name] = (e.muscle, []) }
                sets[e.name, default: []] += done
            }
            for (name, done) in sets { found[name]?.sessions.append(ExerciseSession(date: w.start, sets: done)) }
        }
        return order.compactMap { name in
            found[name].map { ExerciseProgress(name: name, muscle: $0.muscle, sessions: $0.sessions.reversed()) }
        }
    }
}

struct AxisScale: Equatable {
    let bottom, top, step: Double

    /// Tidy axis limits around the values. It doesn't start at zero, because changes in strength are small.
    init(_ values: [Double], minStep: Double) {
        var lo = values.min() ?? 0
        var hi = values.max() ?? 0
        if hi - lo < minStep {
            let pad = max(hi * 0.05, minStep)
            lo -= pad
            hi += pad
        }
        let raw = (hi - lo) / 3
        let p = pow(10, floor(log10(raw)))
        step = max(minStep, ([1, 2, 5, 10].first { $0 * p >= raw * 0.999 } ?? 10) * p)
        bottom = max(0, floor(lo / step) * step)
        top = ceil(hi / step) * step
    }

    var ticks: [Double] { Array(stride(from: bottom, through: top + step / 100, by: step)) }
}
