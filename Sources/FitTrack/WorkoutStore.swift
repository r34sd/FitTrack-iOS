import Foundation
import SwiftUI

@MainActor
final class WorkoutStore: ObservableObject {
    @Published var workouts: [Workout] = [] { didSet { save() } }
    @Published var active: Workout? { didSet { save() } }
    @Published var restEndsAt: Date?
    @Published var selectedTab = 0

    @Published var weeklyGoal: Int { didSet { defaults.set(weeklyGoal, forKey: "weeklyGoal") } }
    @Published var restSeconds: Int { didSet { defaults.set(restSeconds, forKey: "restSeconds") } }
    @Published var useKg: Bool { didSet { defaults.set(useKg, forKey: "useKg") } }
    @Published var musicService: MusicService { didSet { defaults.set(musicService.rawValue, forKey: "musicService") } }
    @Published var dailyGoalMinutes: Int { didSet { defaults.set(dailyGoalMinutes, forKey: "dailyGoalMinutes") } }
    @Published var weightKg: Double { didSet { defaults.set(weightKg, forKey: "weightKg") } }
    @Published var stepGoal: Int { didSet { defaults.set(stepGoal, forKey: "stepGoal") } }
    @Published var gymProgramme: GymProgramme { didSet { defaults.set(gymProgramme.rawValue, forKey: "gymProgramme") } }
    @Published var profile: UserProfile {
        didSet { if let data = try? JSONEncoder().encode(profile) { defaults.set(data, forKey: "profile") } }
    }
    @Published private var waterCount: Int { didSet { defaults.set(waterCount, forKey: "waterCount") } }
    @Published private var waterDay: String { didSet { defaults.set(waterDay, forKey: "waterDay") } }
    @Published var toast: Toast?

    private let defaults = UserDefaults.standard
    private var loading = false

    private struct Snapshot: Codable {
        var workouts: [Workout]
        var active: Workout?
    }

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fittrack.json")
    }

    init() {
        let d = UserDefaults.standard
        weeklyGoal = d.object(forKey: "weeklyGoal") as? Int ?? 4
        restSeconds = d.object(forKey: "restSeconds") as? Int ?? 90
        useKg = d.object(forKey: "useKg") as? Bool ?? true
        musicService = MusicService(rawValue: d.string(forKey: "musicService") ?? "") ?? .appleMusic
        dailyGoalMinutes = d.object(forKey: "dailyGoalMinutes") as? Int ?? 30
        weightKg = d.object(forKey: "weightKg") as? Double ?? 70
        stepGoal = d.object(forKey: "stepGoal") as? Int ?? 10_000
        gymProgramme = GymProgramme(rawValue: d.string(forKey: "gymProgramme") ?? "") ?? .dumbbells
        profile = (d.data(forKey: "profile")).flatMap { try? JSONDecoder().decode(UserProfile.self, from: $0) } ?? UserProfile()
        waterCount = d.object(forKey: "waterCount") as? Int ?? 0
        waterDay = d.string(forKey: "waterDay") ?? ""
        load()
    }

    // MARK: Daily tracking

    private static func dayKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Glasses of water today (resets each day).
    var waterGlasses: Int { waterDay == Self.dayKey() ? waterCount : 0 }

    func changeWater(_ delta: Int) {
        let current = waterGlasses
        waterDay = Self.dayKey()
        waterCount = min(30, max(0, current + delta))
    }

    func estimateCalories(_ type: ActivityType, minutes: Int) -> Int {
        Int((type.met * weightKg * Double(minutes) / 60).rounded())
    }

    func calories(of w: Workout) -> Int {
        w.loggedCalories ?? estimateCalories(w.kind, minutes: w.activeMinutes)
    }

    var todayWorkouts: [Workout] {
        workouts.filter { Calendar.current.isDateInToday($0.start) }
    }

    var todayMinutes: Int { todayWorkouts.reduce(0) { $0 + $1.activeMinutes } }
    var todayCalories: Int { todayWorkouts.reduce(0) { $0 + calories(of: $1) } }

    /// Minutes per day for the last 7 days, oldest first (today last).
    var dailyStats: [DayStat] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<7).reversed().compactMap { i in
            guard let day = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            let minutes = workouts
                .filter { cal.isDate($0.start, inSameDayAs: day) }
                .reduce(0) { $0 + $1.activeMinutes }
            return DayStat(day: day, minutes: minutes)
        }
    }

    func logWorkout(_ type: ActivityType, minutes: Int) {
        let now = Date()
        let w = Workout(name: type.label,
                        start: now.addingTimeInterval(-Double(minutes) * 60),
                        end: now,
                        activity: type,
                        loggedMinutes: minutes,
                        loggedCalories: estimateCalories(type, minutes: minutes))
        workouts.insert(w, at: 0)
        show(Toast(message: "\(minutes) min of \(type.label) saved"))
    }

    /// Saves a session recorded live with the motion sensors.
    func logTracked(_ s: MotionTracker.LiveSession, end: Date = Date()) {
        let minutes = max(1, Int((end.timeIntervalSince(s.start) / 60).rounded()))
        let w = Workout(name: s.type.label, start: s.start, end: end,
                        activity: s.type, loggedMinutes: minutes,
                        loggedCalories: estimateCalories(s.type, minutes: minutes),
                        steps: s.steps, distanceMeters: s.distance > 0 ? s.distance : nil)
        workouts.insert(w, at: 0)
        show(Toast(message: "\(s.type.label) saved · \(minutes) min · \(s.steps) steps"))
    }

    func deleteWorkout(_ w: Workout) {
        workouts.removeAll { $0.id == w.id }
        show(Toast(message: "\(w.name) removed", actionTitle: "Undo") { [weak self] in
            self?.restoreWorkout(w)
        })
    }

    func restoreWorkout(_ w: Workout) {
        guard !workouts.contains(where: { $0.id == w.id }) else { return }
        let index = workouts.firstIndex { $0.start < w.start } ?? workouts.count
        workouts.insert(w, at: index)
    }

    func show(_ t: Toast) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = t }
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        loading = true
        workouts = snap.workouts
        active = snap.active
        loading = false
    }

    private func save() {
        guard !loading else { return }
        let snap = Snapshot(workouts: workouts, active: active)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Workout actions

    func startWorkout() {
        active = Workout(name: Self.defaultName(), start: Date())
        selectedTab = 1
    }

    func startPlan(_ plan: GymPlan) {
        var w = Workout(name: plan.name, start: Date())
        w.exercises = plan.exercises(history: workouts)
        active = w
        selectedTab = 1
    }

    func repeatWorkout(_ old: Workout) {
        var w = Workout(name: old.name, start: Date())
        w.exercises = old.exercises.map { ex in
            WorkoutExercise(name: ex.name, muscle: ex.muscle,
                            sets: ex.sets.map { SetEntry(reps: $0.reps, weight: $0.weight) }, target: ex.target)
        }
        active = w
        selectedTab = 1
    }

    func addExercise(_ template: ExerciseTemplate) {
        guard active != nil else { return }
        let sets = lastSets(for: template.name)
            ?? Array(repeating: SetEntry(reps: template.muscle == .cardio ? 20 : 10, weight: 0),
                     count: template.muscle == .cardio ? 1 : 3).map { SetEntry(reps: $0.reps, weight: $0.weight) }
        active?.exercises.append(WorkoutExercise(name: template.name, muscle: template.muscle, sets: sets))
    }

    func removeExercise(id: UUID) {
        active?.exercises.removeAll { $0.id == id }
    }

    /// Pre-fills a new exercise with what you did last time.
    private func lastSets(for name: String) -> [SetEntry]? {
        for w in workouts {
            if let ex = w.exercises.first(where: { $0.name == name }), !ex.sets.isEmpty {
                return ex.sets.map { SetEntry(reps: $0.reps, weight: $0.weight) }
            }
        }
        return nil
    }

    func finishWorkout() {
        guard var w = active else { return }
        w.end = Date()
        w.exercises = w.exercises
            .map { ex in var e = ex; e.sets = e.sets.filter(\.done); return e }
            .filter { !$0.sets.isEmpty }
        w.activity = .strength
        w.loggedCalories = estimateCalories(.strength, minutes: w.activeMinutes)
        if !w.exercises.isEmpty {
            workouts.insert(w, at: 0)
            show(Toast(message: "\(w.name) saved · \(w.activeMinutes) min"))
        }
        active = nil
        restEndsAt = nil
        selectedTab = 0
    }

    func discardWorkout() {
        active = nil
        restEndsAt = nil
    }

    func startRest() {
        restEndsAt = Date().addingTimeInterval(TimeInterval(restSeconds))
    }

    func deleteWorkouts(at offsets: IndexSet) {
        workouts.remove(atOffsets: offsets)
    }

    // MARK: Stats

    var unit: String { useKg ? "kg" : "lb" }

    func fmt(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    var thisWeekCount: Int {
        let cal = Calendar.current
        return workouts.filter { cal.isDate($0.start, equalTo: Date(), toGranularity: .weekOfYear) }.count
    }

    var dayStreak: Int {
        let cal = Calendar.current
        let days = Set(workouts.map { cal.startOfDay(for: $0.start) })
        var day = cal.startOfDay(for: Date())
        if !days.contains(day) {
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    var weeklyStats: [WeekStat] {
        let cal = Calendar.current
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        return (0..<8).reversed().compactMap { i in
            guard let ws = cal.date(byAdding: .weekOfYear, value: -i, to: thisWeek),
                  let we = cal.date(byAdding: .day, value: 7, to: ws) else { return nil }
            let inWeek = workouts.filter { $0.start >= ws && $0.start < we }
            return WeekStat(weekStart: ws, volume: inWeek.reduce(0) { $0 + $1.volume }, count: inWeek.count)
        }
    }

    var personalRecords: [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        for w in workouts {
            for e in w.exercises {
                let b = e.bestWeight
                if b > 0, b > (best[e.name]?.weight ?? 0) {
                    best[e.name] = PersonalRecord(name: e.name, weight: b, date: w.start)
                }
            }
        }
        return best.values.sorted { $0.weight > $1.weight }
    }

    static func defaultName() -> String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Morning Workout"
        case 12..<17: return "Afternoon Workout"
        case 17..<22: return "Evening Workout"
        default: return "Night Workout"
        }
    }
}
