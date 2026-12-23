import Foundation

enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case chest = "Chest"
    case back = "Back"
    case legs = "Legs"
    case shoulders = "Shoulders"
    case arms = "Arms"
    case core = "Core"
    case cardio = "Cardio"
    case other = "Other"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .chest: return "figure.strengthtraining.traditional"
        case .back: return "figure.rower"
        case .legs: return "figure.step.training"
        case .shoulders: return "figure.arms.open"
        case .arms: return "dumbbell.fill"
        case .core: return "figure.core.training"
        case .cardio: return "figure.run"
        case .other: return "star.fill"
        }
    }
}

struct ExerciseTemplate: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var muscle: MuscleGroup
}

struct SetEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    var reps: Int
    var weight: Double
    var done = false
}

struct WorkoutExercise: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var muscle: MuscleGroup
    var sets: [SetEntry]

    var volume: Double {
        sets.filter(\.done).reduce(0) { $0 + Double($1.reps) * $1.weight }
    }

    var bestWeight: Double {
        sets.filter(\.done).map(\.weight).max() ?? 0
    }
}

/// Activity types for quick logging (same set and MET values as the Android app).
enum ActivityType: String, Codable, CaseIterable, Identifiable {
    case running, walking, hiking, cycling, swimming, strength, hiit, yoga, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .running: return "Running"
        case .walking: return "Walking"
        case .hiking: return "Hiking"
        case .cycling: return "Cycling"
        case .swimming: return "Swimming"
        case .strength: return "Strength"
        case .hiit: return "HIIT"
        case .yoga: return "Yoga"
        case .other: return "Other"
        }
    }

    var symbol: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .hiking: return "figure.hiking"
        case .cycling: return "figure.outdoor.cycle"
        case .swimming: return "figure.pool.swim"
        case .strength: return "figure.strengthtraining.traditional"
        case .hiit: return "figure.highintensity.intervaltraining"
        case .yoga: return "figure.yoga"
        case .other: return "figure.mixed.cardio"
        }
    }

    /// Metabolic equivalent, used for the calorie estimate.
    var met: Double {
        switch self {
        case .running: return 9.8
        case .walking: return 3.5
        case .hiking: return 6.0
        case .cycling: return 7.5
        case .swimming: return 8.0
        case .strength: return 5.0
        case .hiit: return 8.0
        case .yoga: return 2.5
        case .other: return 4.0
        }
    }
}

struct Workout: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    var end: Date?
    var exercises: [WorkoutExercise] = []
    /// Set for quick-logged sessions (and for finished strength sessions).
    var activity: ActivityType? = nil
    var loggedMinutes: Int? = nil
    var loggedCalories: Int? = nil
    /// Recorded by the motion sensors during a live-tracked session.
    var steps: Int? = nil
    var distanceMeters: Double? = nil
    /// GPS track for map-tracked sessions.
    var route: [RoutePoint]? = nil
    var elevationGain: Double? = nil
    /// Altitude samples (metres) along the route, for the elevation profile.
    var altitudes: [Double]? = nil
    /// Logged automatically from the motion sensors' activity history.
    var autoDetected: Bool? = nil
    /// Result of the 12-minute stamina test, if this run was one.
    var staminaTestVO2: Double? = nil

    var volume: Double { exercises.reduce(0) { $0 + $1.volume } }
    var completedSets: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.done).count } }
    var duration: TimeInterval { (end ?? Date()).timeIntervalSince(start) }

    var kind: ActivityType { activity ?? .strength }
    var activeMinutes: Int { loggedMinutes ?? max(1, Int((duration / 60).rounded())) }
    var isStrengthSession: Bool { !exercises.isEmpty }
}

struct RoutePoint: Codable, Hashable {
    var lat: Double
    var lon: Double
}

struct DayStat: Identifiable {
    let day: Date
    let minutes: Int
    var id: Date { day }
}

struct PersonalRecord: Identifiable {
    let name: String
    let weight: Double
    let date: Date
    var id: String { name }
}

struct WeekStat: Identifiable {
    let weekStart: Date
    let volume: Double
    let count: Int
    var id: Date { weekStart }
}

extension ExerciseTemplate {
    static let library: [ExerciseTemplate] = [
        .init(name: "Bench Press", muscle: .chest),
        .init(name: "Incline Dumbbell Press", muscle: .chest),
        .init(name: "Push-up", muscle: .chest),
        .init(name: "Chest Fly", muscle: .chest),
        .init(name: "Deadlift", muscle: .back),
        .init(name: "Pull-up", muscle: .back),
        .init(name: "Barbell Row", muscle: .back),
        .init(name: "Lat Pulldown", muscle: .back),
        .init(name: "Squat", muscle: .legs),
        .init(name: "Leg Press", muscle: .legs),
        .init(name: "Lunge", muscle: .legs),
        .init(name: "Romanian Deadlift", muscle: .legs),
        .init(name: "Calf Raise", muscle: .legs),
        .init(name: "Overhead Press", muscle: .shoulders),
        .init(name: "Lateral Raise", muscle: .shoulders),
        .init(name: "Face Pull", muscle: .shoulders),
        .init(name: "Bicep Curl", muscle: .arms),
        .init(name: "Hammer Curl", muscle: .arms),
        .init(name: "Tricep Pushdown", muscle: .arms),
        .init(name: "Dips", muscle: .arms),
        .init(name: "Plank", muscle: .core),
        .init(name: "Crunch", muscle: .core),
        .init(name: "Hanging Leg Raise", muscle: .core),
        .init(name: "Running", muscle: .cardio),
        .init(name: "Cycling", muscle: .cardio),
        .init(name: "Rowing Machine", muscle: .cardio),
        .init(name: "Jump Rope", muscle: .cardio),
    ]
}

func durationString(_ interval: TimeInterval) -> String {
    let s = max(0, Int(interval))
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}
