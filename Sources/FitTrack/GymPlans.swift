import Foundation

// Exercises and gym plans, the same as the Android app's GymPlans.kt.

enum Equipment: String, Codable {
    case dumbbell = "Dumbbells"
    case barbell = "Barbell"
    case cable = "Cable"
    case machine = "Machine"
    case bodyweight = "Bodyweight"
    case other = "Other"
}

struct ExerciseTemplate: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var muscle: MuscleGroup
    var equipment: Equipment = .other
    /// One line on doing it well.
    var tip: String? = nil
}

extension ExerciseTemplate {
    /// Names are what saved workouts are matched by, so don't rename them.
    static let library: [ExerciseTemplate] = [
        .init(name: "Bench Press", muscle: .chest, equipment: .barbell,
              tip: "Feet flat, shoulder blades squeezed. Lower to mid-chest. Use a spotter or safety bars."),
        .init(name: "Dumbbell Bench Press", muscle: .chest, equipment: .dumbbell,
              tip: "Lower until your elbows are just below the bench, then press up and slightly in."),
        .init(name: "Incline Dumbbell Press", muscle: .chest, equipment: .dumbbell,
              tip: "Set the bench to about 30°. Keep your elbows about 45° from your sides."),
        .init(name: "Chest Fly", muscle: .chest, equipment: .cable,
              tip: "Keep a slight bend in the elbows and bring your hands together in a wide arc."),
        .init(name: "Push-up", muscle: .chest, equipment: .bodyweight,
              tip: "Keep a straight line from head to heels. Raise your hands on a bench to make it easier."),
        .init(name: "Deadlift", muscle: .back, equipment: .barbell,
              tip: "Bar over mid-foot, back flat. Push the floor away and keep the bar close to your legs."),
        .init(name: "Barbell Row", muscle: .back, equipment: .barbell,
              tip: "Hinge at the hips with a flat back and pull the bar to your lower ribs."),
        .init(name: "One-arm Dumbbell Row", muscle: .back, equipment: .dumbbell,
              tip: "One hand on the bench, back flat. Pull your elbow towards your hip."),
        .init(name: "Chest-supported Dumbbell Row", muscle: .back, equipment: .dumbbell,
              tip: "Lie face down on a low incline bench and squeeze your shoulder blades at the top."),
        .init(name: "Lat Pulldown", muscle: .back, equipment: .cable,
              tip: "Pull the bar to your upper chest without leaning far back."),
        .init(name: "Seated Cable Row", muscle: .back, equipment: .cable,
              tip: "Sit tall, pull to your stomach and let your arms straighten fully."),
        .init(name: "Pull-up", muscle: .back, equipment: .bodyweight,
              tip: "Start from a full hang. Use a band or the assisted machine if you need to."),
        .init(name: "Squat", muscle: .legs, equipment: .barbell,
              tip: "Brace, sit down between your hips and keep your heels down. Set the safety bars."),
        .init(name: "Goblet Squat", muscle: .legs, equipment: .dumbbell,
              tip: "Hold one dumbbell upright at your chest and squat as deep as you can with heels down."),
        .init(name: "Bulgarian Split Squat", muscle: .legs, equipment: .dumbbell,
              tip: "Back foot on a bench. Drop straight down and push through your front heel."),
        .init(name: "Dumbbell Romanian Deadlift", muscle: .legs, equipment: .dumbbell,
              tip: "Soft knees, push your hips back and stop when your hamstrings feel tight."),
        .init(name: "Romanian Deadlift", muscle: .legs, equipment: .barbell,
              tip: "Soft knees, push your hips back and keep the bar against your legs."),
        .init(name: "Dumbbell Hip Thrust", muscle: .legs, equipment: .dumbbell,
              tip: "Upper back on a bench, dumbbell on your hips. Squeeze your glutes at the top."),
        .init(name: "Lunge", muscle: .legs, equipment: .dumbbell,
              tip: "Take a long step and lower until your back knee is just above the floor."),
        .init(name: "Leg Press", muscle: .legs, equipment: .machine,
              tip: "Lower until your knees reach about 90°. Don't lock them out at the top."),
        .init(name: "Leg Curl", muscle: .legs, equipment: .machine,
              tip: "Curl smoothly and take about 3 seconds to lower."),
        .init(name: "Leg Extension", muscle: .legs, equipment: .machine,
              tip: "Pause for a second at the top and lower slowly."),
        .init(name: "Calf Raise", muscle: .legs, equipment: .machine,
              tip: "Stretch at the bottom, then pause at the top."),
        .init(name: "Overhead Press", muscle: .shoulders, equipment: .barbell,
              tip: "Squeeze your glutes and press straight up without leaning back."),
        .init(name: "Dumbbell Shoulder Press", muscle: .shoulders, equipment: .dumbbell,
              tip: "Start at ear height and press up without arching your lower back."),
        .init(name: "Lateral Raise", muscle: .shoulders, equipment: .dumbbell,
              tip: "Go light. Lift out to shoulder height, leading with your elbows."),
        .init(name: "Face Pull", muscle: .shoulders, equipment: .cable,
              tip: "Pull the rope towards your eyes and finish with your hands apart."),
        .init(name: "Bicep Curl", muscle: .arms, equipment: .dumbbell,
              tip: "Keep your elbows by your sides and don't swing."),
        .init(name: "Hammer Curl", muscle: .arms, equipment: .dumbbell,
              tip: "Palms face each other the whole way."),
        .init(name: "Overhead Tricep Extension", muscle: .arms, equipment: .dumbbell,
              tip: "Hold one dumbbell with both hands and lower it behind your head, elbows forward."),
        .init(name: "Tricep Pushdown", muscle: .arms, equipment: .cable,
              tip: "Pin your elbows to your sides and straighten your arms fully."),
        .init(name: "Dips", muscle: .arms, equipment: .bodyweight,
              tip: "Lower until your upper arms are level with the floor, shoulders down."),
        .init(name: "Plank", muscle: .core, equipment: .bodyweight,
              tip: "Squeeze your glutes and keep your hips level."),
        .init(name: "Dead Bug", muscle: .core, equipment: .bodyweight,
              tip: "Press your lower back into the floor as the opposite arm and leg reach out."),
        .init(name: "Crunch", muscle: .core, equipment: .bodyweight,
              tip: "Curl your ribs towards your hips. Don't pull on your neck."),
        .init(name: "Hanging Leg Raise", muscle: .core, equipment: .bodyweight,
              tip: "Raise your legs without swinging. Bend your knees to make it easier."),
        .init(name: "Cable Crunch", muscle: .core, equipment: .cable,
              tip: "Kneel and curl your ribs towards your hips. Your hips stay still."),
        .init(name: "Running", muscle: .cardio, equipment: .other),
        .init(name: "Cycling", muscle: .cardio, equipment: .machine),
        .init(name: "Rowing Machine", muscle: .cardio, equipment: .machine),
        .init(name: "Jump Rope", muscle: .cardio, equipment: .other),
    ]

    private static let byName = Dictionary(library.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    static func named(_ name: String) -> ExerciseTemplate? { byName[name] }
}

struct PlanItem: Hashable {
    let exercise: String
    let sets: Int
    let reps: ClosedRange<Int>
    var eachSide = false

    var target: String { "\(sets) × \(reps.lowerBound)–\(reps.upperBound)" + (eachSide ? " each side" : "") }
}

struct GymPlan: Hashable {
    let name: String
    let short: String
    let focus: String
    let items: [PlanItem]

    var sets: Int { items.reduce(0) { $0 + $1.sets } }
    /// About three minutes a set, including rest.
    var minutes: Int { (sets * 3 + 2) / 5 * 5 }

    /// The exercises, filled in with the weights and reps from the last time each was done. `history` is newest first.
    func exercises(history: [Workout]) -> [WorkoutExercise] {
        items.map { item in
            let last = history.lazy.compactMap { w in
                w.exercises.first { $0.name == item.exercise && !$0.sets.isEmpty }
            }.first?.sets ?? []
            let sets = (0..<item.sets).map { i in
                let old = i < last.count ? last[i] : last.last
                return SetEntry(reps: old?.reps ?? item.reps.lowerBound, weight: old?.weight ?? 0)
            }
            return WorkoutExercise(name: item.exercise, muscle: ExerciseTemplate.named(item.exercise)?.muscle ?? .other,
                                   sets: sets, target: item.target)
        }
    }
}

/// Plans done in rotation. Both programmes train every big muscle group at least twice a week.
enum GymProgramme: String, CaseIterable {
    case dumbbells = "Dumbbells"
    case fullGym = "Full gym"

    var schedule: String {
        switch self {
        case .dumbbells: return "3 days a week, alternating A and B, with a rest day in between. You need dumbbells and a bench."
        case .fullGym: return "4 days a week, in this order. Rest a day after Lower A. Uses dumbbells, barbell, cables and machines."
        }
    }

    var plans: [GymPlan] { self == .dumbbells ? Self.dumbbellPlans : Self.gymPlans }

    /// The plan after the last one done. `history` is newest first.
    func next(history: [Workout]) -> GymPlan {
        let last = history.lazy.compactMap { w in plans.firstIndex { $0.name == w.name } }.first ?? -1
        return plans[(last + 1) % plans.count]
    }

    private static let dumbbellPlans = [
        GymPlan(name: "Dumbbell Full Body A", short: "Day A", focus: "Whole body", items: [
            PlanItem(exercise: "Goblet Squat", sets: 3, reps: 8...12),
            PlanItem(exercise: "Dumbbell Bench Press", sets: 3, reps: 8...12),
            PlanItem(exercise: "One-arm Dumbbell Row", sets: 3, reps: 8...12, eachSide: true),
            PlanItem(exercise: "Dumbbell Romanian Deadlift", sets: 3, reps: 8...12),
            PlanItem(exercise: "Dumbbell Shoulder Press", sets: 3, reps: 8...12),
            PlanItem(exercise: "Dead Bug", sets: 2, reps: 8...12, eachSide: true),
        ]),
        GymPlan(name: "Dumbbell Full Body B", short: "Day B", focus: "Whole body and arms", items: [
            PlanItem(exercise: "Bulgarian Split Squat", sets: 3, reps: 8...12, eachSide: true),
            PlanItem(exercise: "Incline Dumbbell Press", sets: 3, reps: 8...12),
            PlanItem(exercise: "Chest-supported Dumbbell Row", sets: 3, reps: 8...12),
            PlanItem(exercise: "Dumbbell Hip Thrust", sets: 3, reps: 10...15),
            PlanItem(exercise: "Lateral Raise", sets: 2, reps: 12...15),
            PlanItem(exercise: "Bicep Curl", sets: 2, reps: 10...15),
            PlanItem(exercise: "Overhead Tricep Extension", sets: 2, reps: 10...15),
        ]),
    ]

    private static let gymPlans = [
        GymPlan(name: "Gym Upper A", short: "Upper A", focus: "Chest, back, shoulders and arms", items: [
            PlanItem(exercise: "Bench Press", sets: 3, reps: 6...10),
            PlanItem(exercise: "Seated Cable Row", sets: 3, reps: 8...12),
            PlanItem(exercise: "Dumbbell Shoulder Press", sets: 3, reps: 8...12),
            PlanItem(exercise: "Lat Pulldown", sets: 3, reps: 8...12),
            PlanItem(exercise: "Lateral Raise", sets: 2, reps: 12...15),
            PlanItem(exercise: "Tricep Pushdown", sets: 2, reps: 10...15),
            PlanItem(exercise: "Bicep Curl", sets: 2, reps: 10...15),
        ]),
        GymPlan(name: "Gym Lower A", short: "Lower A", focus: "Legs and core, squat first", items: [
            PlanItem(exercise: "Squat", sets: 3, reps: 6...10),
            PlanItem(exercise: "Dumbbell Romanian Deadlift", sets: 3, reps: 8...12),
            PlanItem(exercise: "Leg Press", sets: 2, reps: 10...15),
            PlanItem(exercise: "Leg Curl", sets: 3, reps: 10...15),
            PlanItem(exercise: "Calf Raise", sets: 3, reps: 10...15),
            PlanItem(exercise: "Cable Crunch", sets: 2, reps: 10...15),
        ]),
        GymPlan(name: "Gym Upper B", short: "Upper B", focus: "Back, chest, shoulders and arms", items: [
            PlanItem(exercise: "Incline Dumbbell Press", sets: 3, reps: 8...12),
            PlanItem(exercise: "Pull-up", sets: 3, reps: 5...10),
            PlanItem(exercise: "Chest Fly", sets: 2, reps: 10...15),
            PlanItem(exercise: "One-arm Dumbbell Row", sets: 3, reps: 8...12, eachSide: true),
            PlanItem(exercise: "Face Pull", sets: 3, reps: 12...15),
            PlanItem(exercise: "Hammer Curl", sets: 2, reps: 10...15),
            PlanItem(exercise: "Overhead Tricep Extension", sets: 2, reps: 10...15),
        ]),
        GymPlan(name: "Gym Lower B", short: "Lower B", focus: "Legs and core, deadlift first", items: [
            PlanItem(exercise: "Deadlift", sets: 3, reps: 5...8),
            PlanItem(exercise: "Bulgarian Split Squat", sets: 3, reps: 8...12, eachSide: true),
            PlanItem(exercise: "Leg Extension", sets: 3, reps: 10...15),
            PlanItem(exercise: "Leg Curl", sets: 2, reps: 10...15),
            PlanItem(exercise: "Calf Raise", sets: 3, reps: 10...15),
            PlanItem(exercise: "Hanging Leg Raise", sets: 2, reps: 8...15),
        ]),
    ]
}
