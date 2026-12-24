import SwiftUI

/// The Workouts tab: quick logging + history, or the live strength session when one is running.
struct WorkoutView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var motion: MotionTracker

    var body: some View {
        NavigationStack {
            Group {
                if store.active != nil {
                    ActiveWorkoutView()
                } else if motion.session != nil {
                    LiveSessionView()
                        .toolbar(.hidden, for: .navigationBar)
                } else {
                    LogWorkoutScreen()
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
            .navigationDestination(for: Workout.self) { WorkoutDetail(workout: $0) }
        }
    }
}

// MARK: - Log workout

private let quickDurations = [10, 20, 30, 45, 60]

struct LogWorkoutScreen: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var motion: MotionTracker
    @EnvironmentObject var routes: RouteTracker
    @AppStorage("lastActivity") private var type: ActivityType = .running
    @State private var minutes: Double = 30

    var body: some View {
        let mins = Int(minutes)
        let kcal = store.estimateCalories(type, minutes: mins)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenHeader(overline: "New session", title: "Log workout")

                GymPlanCard()

                PremiumCard {
                    Overline("Activity")
                    ActivityGrid(selected: $type)
                        .padding(.top, 14)
                }

                PremiumCard {
                    Overline("Duration")
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(mins)")
                            .font(.displayMedium)
                            .tracking(-1.5)
                            .foregroundStyle(Ink.text)
                            .contentTransition(.numericText())
                        Text("min")
                            .font(.titleLarge)
                            .foregroundStyle(Ink.text2)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Overline("Est. burn")
                            Text("\(kcal) kcal")
                                .font(.titleLarge.monospacedDigit())
                                .foregroundStyle(Ink.gold)
                                .contentTransition(.numericText())
                        }
                    }
                    .padding(.top, 6)
                    .animation(.snappy, value: mins)

                    Slider(value: $minutes, in: 5...120, step: 5)
                        .tint(Ink.ember)
                        .padding(.top, 10)
                        .onChange(of: mins) { Haptics.tick() }

                    ChipRow(values: quickDurations, selected: mins) { minutes = Double($0) }
                        .padding(.top, 6)
                }

                GradientButton(title: "Log \(mins) min · \(type.label)", symbol: "checkmark") {
                    store.logWorkout(type, minutes: mins)
                }
                .padding(.vertical, 4)

                if type.usesGPS {
                    GradientButton(title: "Track \(type.label.lowercased()) on the map (GPS)",
                                   symbol: "map.fill", colors: Brand.aqua) {
                        routes.start(type)
                        store.selectedTab = 2
                    }
                }

                if type.usesStepSensors && MotionTracker.isAvailable && motion.access != .denied {
                    OutlineButton(title: type.usesGPS ? "Track indoors with motion sensors"
                                                      : "Track \(type.label.lowercased()) live with sensors",
                                  symbol: "sensor.fill") {
                        motion.startSession(type)
                    }
                }

                OutlineButton(title: "Track a strength session (sets & reps)", symbol: "dumbbell") {
                    store.startWorkout()
                }

                SoundtrackCard(playlist: type.playlist, accent: type.playlistAccent)
                    .padding(.top, 8)

                HistorySection()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .inkScreen()
    }
}

extension ActivityType {
    /// Activities the step counter can measure (on foot).
    var usesStepSensors: Bool { self == .running || self == .walking || self == .hiking || self == .hiit || self == .other }

    /// Outdoor activities worth drawing on a map.
    var usesGPS: Bool { self == .running || self == .walking || self == .hiking || self == .cycling }

    /// Which mix fits this activity (mirrors Soundtracks.forWorkout on Android).
    var playlist: Playlist {
        switch self {
        case .hiit, .strength: return .heavyLifting
        case .running, .cycling, .swimming: return .cardio
        case .walking, .other: return .warmUp
        case .hiking: return .rock
        case .yoga: return .coolDown
        }
    }

    var playlistAccent: [Color] {
        switch self {
        case .walking, .other, .yoga: return Brand.aqua
        default: return Brand.ember
        }
    }
}

struct ActivityGrid: View {
    @Binding var selected: ActivityType

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(ActivityType.allCases) { t in
                let isOn = t == selected
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selected = t }
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: t.symbol)
                            .resizable()
                            .scaledToFit()
                            .fontWeight(.medium)
                            .foregroundStyle(isOn ? Ink.ember : Ink.text2)
                            .frame(width: 30, height: 30)
                        Text(t.label)
                            .font(.labelMedium)
                            .foregroundStyle(isOn ? Ink.text : Ink.text2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1.25, contentMode: .fit)
                    .background(isOn ? Ink.ember.opacity(0.12) : Ink.raised, in: shape)
                    .overlay {
                        if isOn {
                            shape.strokeBorder(LinearGradient(colors: Brand.ember, startPoint: .topLeading,
                                                              endPoint: .bottomTrailing), lineWidth: 1.5)
                        } else {
                            shape.strokeBorder(Ink.hairline, lineWidth: 1)
                        }
                    }
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

// MARK: - Soundtrack

/// Recommended songs for the current workout, playable right here.
struct SoundtrackCard: View {
    @EnvironmentObject var player: MusicPlayer
    let playlist: Playlist
    var accent: [Color] = Brand.ember
    @State private var expanded = false

    private let collapsedCount = 4

    var body: some View {
        let shown = expanded ? playlist.tracks : Array(playlist.tracks.prefix(collapsedCount))
        let isThis = player.playlist?.id == playlist.id
        PremiumCard {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Overline("Soundtrack")
                    Text(playlist.name)
                        .font(.titleLarge)
                        .foregroundStyle(Ink.text)
                    Text(playlist.subtitle)
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button {
                    Haptics.confirm()
                    if isThis { player.togglePlay() } else { player.play(playlist) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isThis && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text(isThis && player.isPlaying ? "Pause" : "Play mix")
                            .font(.labelLarge)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(LinearGradient(colors: accent, startPoint: .leading, endPoint: .trailing), in: Capsule())
                }
                .buttonStyle(PressableStyle())
            }

            PillPicker(options: MusicSource.allCases, selection: $player.source) { $0.rawValue }
                .padding(.top, 16)

            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, track in
                    if index > 0 { HairlineDivider() }
                    let current = player.isCurrent(track)
                    Button {
                        Haptics.tap()
                        player.play(playlist, at: index)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "waveform")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(accent[0])
                                .frame(width: 42, height: 42)
                                .background(LinearGradient(colors: accent.map { $0.opacity(0.22) },
                                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.titleMedium)
                                    .foregroundStyle(current ? accent[0] : Ink.text)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.bodySmall)
                                    .foregroundStyle(Ink.text2)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if current && player.isPlaying {
                                Image(systemName: "speaker.wave.2.fill")
                                    .foregroundStyle(accent[0])
                                    .symbolEffect(.variableColor.iterative, isActive: true)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(Ink.text3)
                            }
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.top, 8)

            if playlist.tracks.count > collapsedCount {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(expanded ? "Show less" : "Show all \(playlist.tracks.count) songs")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.labelLarge)
                    .foregroundStyle(Ink.text2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - History

struct HistorySection: View {
    @EnvironmentObject var store: WorkoutStore

    private struct DayGroup: Identifiable {
        let day: Date
        var items: [Workout]
        var id: Date { day }
    }

    private var groups: [DayGroup] {
        let cal = Calendar.current
        var result: [DayGroup] = []
        for w in store.workouts {
            let day = cal.startOfDay(for: w.start)
            if let last = result.last, last.day == day {
                result[result.count - 1].items.append(w)
            } else {
                result.append(DayGroup(day: day, items: [w]))
            }
        }
        return result
    }

    var body: some View {
        HStack {
            Text("History")
                .font(.titleLarge)
                .foregroundStyle(Ink.text)
            Spacer()
            if !store.workouts.isEmpty {
                Text("\(store.workouts.count) total")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text2)
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 2)

        if store.workouts.isEmpty {
            PremiumCard {
                VStack(spacing: 0) {
                    IconBadge(symbol: "clock.arrow.circlepath", tint: Ink.text2, size: 52)
                    Text("No sessions yet")
                        .font(.titleMedium)
                        .foregroundStyle(Ink.text)
                        .padding(.top, 14)
                    Text("Your logged workouts will appear here.")
                        .font(.system(size: 14))
                        .foregroundStyle(Ink.text2)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
        }

        ForEach(groups) { group in
            HStack {
                Overline(friendlyDay(group.day))
                Spacer()
                Overline("\(group.items.reduce(0) { $0 + $1.activeMinutes }) min", color: Ink.text3)
            }
            .padding(.top, 8)
            .padding(.bottom, 2)
            ForEach(group.items) { w in
                HistoryRow(workout: w)
            }
        }
    }

    private func friendlyDay(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

struct HistoryRow: View {
    @EnvironmentObject var store: WorkoutStore
    let workout: Workout

    private var detail: String {
        var parts = ["\(workout.activeMinutes) min", "\(store.calories(of: workout)) kcal"]
        if workout.isStrengthSession { parts.append("\(workout.completedSets) sets") }
        if let steps = workout.steps { parts.append("\(steps.formatted()) steps") }
        if let d = workout.distanceMeters { parts.append(distanceString(d, useKm: store.useKg)) }
        parts.append(workout.start.formatted(date: .omitted, time: .shortened))
        return parts.joined(separator: "  ·  ")
    }

    var body: some View {
        PremiumCard(padding: 0, radius: 24) {
            HStack(spacing: 0) {
                NavigationLink(value: workout) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: workout.kind.symbol, tint: Ink.ember, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(workout.name)
                                    .font(.titleMedium)
                                    .foregroundStyle(Ink.text)
                                    .lineLimit(1)
                                if workout.autoDetected == true {
                                    Text("AUTO")
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(1)
                                        .foregroundStyle(Ink.aqua)
                                        .padding(.horizontal, 6)
                                        .frame(height: 16)
                                        .background(Ink.aqua.opacity(0.14), in: Capsule())
                                }
                            }
                            Text(detail)
                                .font(.bodySmall)
                                .foregroundStyle(Ink.text2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                RoundIconButton(symbol: "trash", size: 38, container: .clear, tint: Ink.text3) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { store.deleteWorkout(workout) }
                }
                .padding(.trailing, 10)
            }
        }
    }
}

// MARK: - Live strength session

struct ActiveWorkoutView: View {
    @EnvironmentObject var store: WorkoutStore
    @State private var showPicker = false
    @State private var confirmDiscard = false

    var body: some View {
        if let workout = Binding($store.active) {
            activeList(workout)
        }
    }

    private func activeList(_ workout: Binding<Workout>) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Overline("Strength session", color: Ink.ember)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(durationString(ctx.date.timeIntervalSince(workout.wrappedValue.start)))
                            .font(.displaySmall)
                            .foregroundStyle(Ink.text)
                    }
                    Text("\(workout.wrappedValue.completedSets) sets · \(store.fmt(workout.wrappedValue.volume)) \(store.unit) lifted")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text2)
                    TextField("Workout name", text: workout.name)
                        .font(.titleMedium)
                        .foregroundStyle(Ink.text)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(Ink.bg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.hairline))
                        .padding(.top, 8)
                }
                .padding(.vertical, 8)

                NavigationLink(value: store.recommendedPlaylist) {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "music.note", tint: Ink.ember, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.recommendedPlaylist.name)
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                            Text(store.recommendationReason)
                                .font(.bodySmall)
                                .foregroundStyle(Ink.text2)
                        }
                    }
                }
            }
            .listRowBackground(Ink.card)

            ForEach(workout.exercises) { $exercise in
                Section {
                    let tip = ExerciseTemplate.named(exercise.name)?.tip
                    if exercise.target != nil || tip != nil {
                        VStack(alignment: .leading, spacing: 2) {
                            if let target = exercise.target {
                                Text("Aim for \(target)")
                                    .font(.labelLarge)
                                    .foregroundStyle(Ink.gold)
                            }
                            if let tip {
                                Text(tip)
                                    .font(.bodySmall)
                                    .foregroundStyle(Ink.text2)
                            }
                        }
                    }
                    ForEach($exercise.sets) { $set in
                        SetRow(number: (exercise.sets.firstIndex { $0.id == set.id } ?? 0) + 1,
                               set: $set,
                               unit: store.unit) {
                            store.startRest()
                        }
                    }
                    .onDelete { exercise.sets.remove(atOffsets: $0) }

                    Button {
                        let last = exercise.sets.last
                        exercise.sets.append(SetEntry(reps: last?.reps ?? 10, weight: last?.weight ?? 0))
                    } label: {
                        Label("Add set", systemImage: "plus")
                            .font(.labelLarge)
                            .foregroundStyle(Ink.ember)
                    }
                } header: {
                    HStack {
                        Image(systemName: exercise.muscle.symbol)
                            .foregroundStyle(Ink.ember)
                        Overline(exercise.name, color: Ink.text)
                        Spacer()
                        Menu {
                            Button("Remove Exercise", role: .destructive) {
                                store.removeExercise(id: exercise.id)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(Ink.text2)
                        }
                    }
                }
                .listRowBackground(Ink.card)
            }

            Section {
                OutlineButton(title: "Add exercise", symbol: "plus") { showPicker = true }
                GradientButton(title: "Finish workout", symbol: "checkmark") { store.finishWorkout() }
                Button("Discard workout", role: .destructive) { confirmDiscard = true }
                    .font(.labelLarge)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                Text("Only sets you tick off are saved.")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text3)
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        }
        .inkList()
        .navigationTitle("Workout")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Ink.bg, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.success, trigger: workout.wrappedValue.completedSets)
        .safeAreaInset(edge: .bottom) { RestBanner() }
        .sheet(isPresented: $showPicker) {
            ExercisePicker { store.addExercise($0) }
        }
        .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { store.discardWorkout() }
        }
    }
}

struct SetRow: View {
    let number: Int
    @Binding var set: SetEntry
    let unit: String
    let onComplete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.titleMedium.monospacedDigit())
                .foregroundStyle(Ink.text3)
                .frame(width: 22)

            numberField(TextField("0", value: $set.weight, format: .number), width: 72, keyboard: .decimalPad)
            Text(unit)
                .font(.labelMedium)
                .foregroundStyle(Ink.text2)

            numberField(TextField("0", value: $set.reps, format: .number), width: 56, keyboard: .numberPad)
            Text("reps")
                .font(.labelMedium)
                .foregroundStyle(Ink.text2)

            Spacer()

            Button {
                set.done.toggle()
                if set.done { onComplete() }
            } label: {
                Image(systemName: set.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.done ? Ink.ember : Ink.text3)
            }
            .buttonStyle(.plain)
        }
        .opacity(set.done ? 0.75 : 1)
    }

    private func numberField(_ field: TextField<Text>, width: CGFloat, keyboard: UIKeyboardType) -> some View {
        field
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.titleMedium.monospacedDigit())
            .foregroundStyle(Ink.text)
            .frame(width: width, height: 38)
            .background(Ink.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Ink.hairline))
    }
}

struct RestBanner: View {
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        if let end = store.restEndsAt {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int(end.timeIntervalSince(ctx.date).rounded(.up)))
                HStack(spacing: 12) {
                    Image(systemName: left > 0 ? "timer" : "bell.fill")
                        .font(.system(size: 18, weight: .bold))
                    VStack(alignment: .leading, spacing: 0) {
                        Overline(left > 0 ? "Rest" : "Rest over", color: .white.opacity(0.85))
                        Text(left > 0 ? "\(left / 60):\(String(format: "%02d", left % 60))" : "Next set!")
                            .font(.titleLarge.monospacedDigit())
                    }
                    Spacer()
                    if left > 0 {
                        pill("+15s") { store.restEndsAt = end.addingTimeInterval(15) }
                    }
                    pill(left > 0 ? "Skip" : "OK") { store.restEndsAt = nil }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(LinearGradient(colors: left > 0 ? Brand.aqua : Brand.gold,
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
        }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.labelLarge)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(.white.opacity(0.22), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}

struct ExercisePicker: View {
    let onPick: (ExerciseTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var trimmed: String { search.trimmingCharacters(in: .whitespaces) }

    private var filtered: [ExerciseTemplate] {
        trimmed.isEmpty
            ? ExerciseTemplate.library
            : ExerciseTemplate.library.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed) || $0.equipment.rawValue.localizedCaseInsensitiveContains(trimmed)
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if !trimmed.isEmpty,
                   !ExerciseTemplate.library.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                    Button {
                        pick(ExerciseTemplate(name: trimmed, muscle: .other))
                    } label: {
                        Label("Add \"\(trimmed)\"", systemImage: "plus.circle.fill")
                            .foregroundStyle(Ink.ember)
                    }
                    .listRowBackground(Ink.card)
                }
                ForEach(MuscleGroup.allCases) { group in
                    let items = filtered.filter { $0.muscle == group }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { item in
                                Button {
                                    pick(item)
                                } label: {
                                    Label {
                                        HStack {
                                            Text(item.name).foregroundStyle(Ink.text)
                                            Spacer()
                                            if item.equipment != .other {
                                                Text(item.equipment.rawValue)
                                                    .font(.labelMedium)
                                                    .foregroundStyle(Ink.text2)
                                            }
                                        }
                                    } icon: {
                                        Image(systemName: group.symbol).foregroundStyle(Ink.ember)
                                    }
                                }
                            }
                        } header: {
                            Overline(group.rawValue)
                        }
                        .listRowBackground(Ink.card)
                    }
                }
            }
            .inkList()
            .searchable(text: $search, prompt: "Search by name or equipment")
            .navigationTitle("Add Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func pick(_ item: ExerciseTemplate) {
        onPick(item)
        dismiss()
    }
}
