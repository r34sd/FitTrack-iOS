import SwiftUI

private struct TimerPreset: Hashable {
    let name: String
    let work: Int
    let rest: Int
    let rounds: Int

    static let all = [
        TimerPreset(name: "Tabata", work: 20, rest: 10, rounds: 8),
        TimerPreset(name: "Classic", work: 40, rest: 20, rounds: 8),
        TimerPreset(name: "Endurance", work: 60, rest: 30, rounds: 6),
    ]
}

private func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

/// Interval (HIIT) timer: alternates work and rest phases for a number of rounds.
/// Time is kept against the wall clock, so it stays right after the app is backgrounded.
@MainActor
final class IntervalTimer: ObservableObject {
    @Published var workSec = 40 { didSet { if !started { remaining = workSec } } }
    @Published var restSec = 20
    @Published var rounds = 8

    @Published private(set) var running = false
    @Published private(set) var started = false
    @Published private(set) var isWork = true
    @Published private(set) var round = 1
    @Published private(set) var remaining = 40
    @Published private(set) var finished = false
    @Published var logged = false

    private var phaseEnd: Date?
    private var ticker: Timer?

    var totalSec: Int { workSec * rounds + restSec * (rounds - 1) }
    var totalMinutes: Int { max(1, (totalSec + 59) / 60) }
    var phaseTotal: Int { isWork ? workSec : restSec }

    func toggle() {
        if finished { reset() }
        if !started {
            started = true
            remaining = workSec
        }
        if running {
            running = false
            ticker?.invalidate()
            if let end = phaseEnd { remaining = max(1, Int(end.timeIntervalSinceNow.rounded(.up))) }
            phaseEnd = nil
        } else {
            running = true
            phaseEnd = Date().addingTimeInterval(TimeInterval(remaining))
            startTicker()
        }
    }

    func reset() {
        ticker?.invalidate()
        running = false; started = false; finished = false; logged = false
        isWork = true; round = 1; remaining = workSec
        phaseEnd = nil
    }

    /// Skip to the next phase.
    func skip() {
        advance(from: Date())
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard running, var end = phaseEnd else { return }
        let now = Date()
        // Catch up on any phases that ended while the app was in the background.
        while end <= now && running {
            advance(from: end)
            guard let next = phaseEnd else { return }
            end = next
        }
        let left = max(0, Int(end.timeIntervalSince(now).rounded(.up)))
        if left != remaining { remaining = left }
    }

    private func advance(from boundary: Date) {
        if isWork && restSec > 0 && round < rounds {
            isWork = false
            remaining = restSec
        } else if round < rounds {
            round += 1
            isWork = true
            remaining = workSec
        } else {
            remaining = 0
            running = false
            finished = true
            ticker?.invalidate()
            phaseEnd = nil
            Haptics.phase()
            return
        }
        if running { phaseEnd = boundary.addingTimeInterval(TimeInterval(remaining)) }
        Haptics.phase()
    }
}

struct TimerScreen: View {
    @EnvironmentObject var store: WorkoutStore
    @StateObject private var timer = IntervalTimer()

    var body: some View {
        let t = timer
        let progress: Double = (t.finished || !t.started || t.phaseTotal == 0)
            ? 1 : Double(t.remaining) / Double(t.phaseTotal)
        let phase = phaseStyle(t)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(overline: "Intervals", title: "Timer")
                    .padding(.bottom, 2)

                PremiumCard(glow: phase.tint) {
                    ZStack {
                        GradientRing(progress: progress, colors: phase.colors, lineWidth: 14)
                            .frame(width: 248, height: 248)
                            .animation(.linear(duration: 0.95), value: progress)
                        VStack(spacing: 4) {
                            Overline(phase.label, color: phase.tint)
                            Text(clock(t.remaining))
                                .font(.displayLarge)
                                .tracking(-2)
                                .foregroundStyle(Ink.text)
                                .contentTransition(.numericText(countsDown: true))
                                .animation(.snappy, value: t.remaining)
                            Text(t.finished ? "\(t.rounds) rounds done" : "Round \(t.round) of \(t.rounds)")
                                .font(.labelLarge)
                                .foregroundStyle(Ink.text2)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 20)

                    HStack {
                        Spacer()
                        RoundIconButton(symbol: "arrow.counterclockwise", size: 56, enabled: t.started) { t.reset() }
                        Spacer()
                        Button {
                            Haptics.confirm()
                            t.toggle()
                        } label: {
                            Image(systemName: t.running ? "pause.fill" : "play.fill")
                                .font(.system(size: 34, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 84, height: 84)
                                .background(LinearGradient(colors: phase.colors, startPoint: .topLeading,
                                                           endPoint: .bottomTrailing), in: Circle())
                                .shadow(color: phase.tint.opacity(0.35), radius: 16, y: 6)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(t.running ? "Pause" : (t.started && !t.finished ? "Resume" : "Start"))
                        Spacer()
                        RoundIconButton(symbol: "forward.end.fill", size: 56, enabled: t.started && !t.finished) { t.skip() }
                        Spacer()
                    }

                    Text("Total session  \(clock(t.totalSec))")
                        .font(.labelMedium.monospacedDigit())
                        .foregroundStyle(Ink.text3)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)

                    if t.finished && !t.logged {
                        GradientButton(title: "Save as HIIT · \(t.totalMinutes) min", symbol: "checkmark") {
                            store.logWorkout(.hiit, minutes: t.totalMinutes)
                            t.logged = true
                        }
                        .padding(.top, 16)
                    }
                }

                SoundtrackCard(playlist: .cardio)

                PremiumCard {
                    Overline("Presets")
                    presetPicker(t)
                        .padding(.top, 12)

                    Overline(t.started ? "Locked while running" : "Custom")
                        .padding(.top, 18)
                        .padding(.bottom, 6)
                    stepper("Work", "\(t.workSec)s", enabled: !t.started,
                            minus: { t.workSec = max(5, t.workSec - 5) },
                            plus: { t.workSec = min(600, t.workSec + 5) })
                    HairlineDivider()
                    stepper("Rest", "\(t.restSec)s", enabled: !t.started,
                            minus: { t.restSec = max(0, t.restSec - 5) },
                            plus: { t.restSec = min(600, t.restSec + 5) })
                    HairlineDivider()
                    stepper("Rounds", "\(t.rounds)", enabled: !t.started,
                            minus: { t.rounds = max(1, t.rounds - 1) },
                            plus: { t.rounds = min(50, t.rounds + 1) })
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .inkScreen()
        // Keep the screen on while the timer is running.
        .onChange(of: t.running) { _, running in
            UIApplication.shared.isIdleTimerDisabled = running
        }
    }

    private func phaseStyle(_ t: IntervalTimer) -> (label: String, colors: [Color], tint: Color) {
        if t.finished { return ("Complete", Brand.gold, Ink.gold) }
        if !t.started { return ("Ready", Brand.ember, Ink.ember) }
        if t.isWork { return ("Work", Brand.ember, Ink.ember) }
        return ("Rest", Brand.aqua, Ink.aqua)
    }

    private func presetPicker(_ t: IntervalTimer) -> some View {
        HStack(spacing: 0) {
            ForEach(TimerPreset.all, id: \.self) { p in
                let selected = t.workSec == p.work && t.restSec == p.rest && t.rounds == p.rounds
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        t.workSec = p.work; t.restSec = p.rest; t.rounds = p.rounds
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(p.name)
                            .font(.labelLarge)
                            .foregroundStyle(selected ? Ink.text : Ink.text2)
                        Text("\(p.work)/\(p.rest) × \(p.rounds)")
                            .font(.labelMedium.monospacedDigit())
                            .foregroundStyle(Ink.text3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(selected ? Ink.high : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(t.started)
            }
        }
        .padding(4)
        .background(Ink.bg, in: Capsule())
        .overlay(Capsule().strokeBorder(Ink.hairline, lineWidth: 1))
        .opacity(t.started ? 0.5 : 1)
    }

    private func stepper(_ label: String, _ value: String, enabled: Bool,
                         minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
                .font(.titleMedium)
                .foregroundStyle(Ink.text)
            Spacer()
            RoundIconButton(symbol: "minus", size: 40, enabled: enabled, action: minus)
            Text(value)
                .font(.titleLarge.monospacedDigit())
                .foregroundStyle(Ink.text)
                .frame(width: 72)
            RoundIconButton(symbol: "plus", size: 40, enabled: enabled, action: plus)
        }
        .padding(.vertical, 10)
    }
}
