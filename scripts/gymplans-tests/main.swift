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

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
