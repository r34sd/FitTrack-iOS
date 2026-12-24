import Foundation

// Checks for Sources/FitTrack/GymPlans.swift. Run with scripts/test-gymplans.sh.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok    \(what)" : "FAIL  \(what)")
    if !ok { failures += 1 }
}

let library = ExerciseTemplate.library
let plans = GymProgramme.allCases.flatMap(\.plans)
check(Set(library.map(\.name)).count == library.count, "exercise names are unique")
check(plans.count == 6 && Set(plans.map(\.name)).count == 6, "six plans with unique names")
check(plans.allSatisfy { $0.items.allSatisfy { ExerciseTemplate.named($0.exercise)?.tip != nil } }, "every planned exercise is known and has a tip")
check(GymProgramme.dumbbells.plans.allSatisfy { $0.items.allSatisfy {
    [.dumbbell, .bodyweight].contains(ExerciseTemplate.named($0.exercise)!.equipment)
} }, "dumbbell plans need no other equipment")

func next(_ names: String...) -> String {
    GymProgramme.fullGym.next(history: names.map { Workout(name: $0, start: Date()) }).name
}
check(next() == "Gym Upper A", "starts with the first plan")
check(next("Running", "Gym Upper A", "Gym Lower B") == "Gym Lower A", "moves on from the last plan done")
check(next("Gym Lower B") == "Gym Upper A", "goes back to the first after the last")

let plan = GymProgramme.dumbbells.plans[0]
let fresh = plan.exercises(history: [])
check(fresh.reduce(0) { $0 + $1.sets.count } == plan.sets && fresh.allSatisfy { $0.sets.allSatisfy { !$0.done && $0.weight == 0 } }, "first time starts empty")
var old = Workout(name: "x", start: Date())
old.exercises = [WorkoutExercise(name: "Goblet Squat", muscle: .legs,
                                 sets: [SetEntry(reps: 12, weight: 20, done: true), SetEntry(reps: 10, weight: 22.5, done: true)])]
let squat = plan.exercises(history: [old])[0]
check(squat.sets.map(\.weight) == [20, 22.5, 22.5] && squat.sets.map(\.reps) == [12, 10, 10], "fills in the last weights and reps")
check(squat.sets.allSatisfy { !$0.done } && squat.target == "3 × 8–12", "sets start unticked, with a target")

// Workouts saved before gym plans existed have no target.
let saved = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Squat","muscle":"Legs","sets":[]}"#
check((try? JSONDecoder().decode(WorkoutExercise.self, from: Data(saved.utf8)))?.name == "Squat", "older saved workouts still open")

// Progress per exercise.
func set(_ reps: Int, _ weight: Double, _ done: Bool = true) -> SetEntry { SetEntry(reps: reps, weight: weight, done: done) }
func session(_ at: Double, _ name: String, _ sets: [SetEntry], _ muscle: MuscleGroup = .chest) -> Workout {
    var w = Workout(name: "w", start: Date(timeIntervalSince1970: at))
    w.exercises = [WorkoutExercise(name: name, muscle: muscle, sets: sets)]
    return w
}
let one = ExerciseSession(date: Date(), sets: [set(10, 60), set(5, 65)])
check(set(1, 100).estimatedMax == 100 && abs(one.value(.estMax) - 80) < 0.001, "estimated max")
check(one.value(.weight) == 65 && one.value(.volume) == 925 && one.best.weight == 60, "weight, volume and best set")
let progress = ExerciseProgress.all([
    session(3, "Bench Press", [set(8, 50), set(8, 90, false)]), session(2, "Push-up", [set(20, 0)]),
    session(1, "Bench Press", [set(8, 45)]), session(4, "Cycling", [set(20, 0)], .cardio), session(5, "Squat", [set(0, 50)]),
])
check(progress.map(\.name) == ["Bench Press", "Push-up"], "most recent exercise first, without cardio or empty sets")
check(progress[0].points(.weight).map { $0.value(.weight) } == [45, 50], "sessions run oldest to newest, ticked sets only")
check(progress[0].metrics == [.estMax, .weight, .volume] && progress[1].metrics == [.reps], "bodyweight moves are charted in reps")
let pull = ExerciseProgress.all([session(1, "Pull-up", [set(8, 0)]), session(2, "Pull-up", [set(5, 10)])])[0]
check(pull.metrics == [.reps, .weight] && pull.points(.weight).count == 1, "added weight gets its own chart")
check(ExerciseProgress.all((1...30).map { session(Double($0), "Squat", [set(5, Double($0))]) })[0].points(.weight).first?.value(.weight) == 11, "keeps the latest 20 sessions")
let axis = AxisScale([42, 60], minStep: 0.5)
check(axis.bottom == 40 && axis.top == 60 && axis.ticks == [40, 50, 60], "axis limits are tidy")
check([[50], [1, 1], [0.5], [8, 12], [900, 5230]].allSatisfy { v in
    let a = AxisScale(v, minStep: 1)
    return a.bottom <= v.min()! && a.top >= v.max()! && a.top > a.bottom && a.bottom >= 0 && a.ticks.count <= 6
}, "axis covers the data")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
