import Combine
import SwiftUI
import UIKit
import UserNotifications

/// Local "drink some water" notifications through the day, with a "Drank a glass" button.
@MainActor
final class WaterReminders: ObservableObject {
    enum Access { case notAsked, allowed, denied }

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "waterRemindersOn"); settingsChanged() } }
    @Published var intervalMinutes: Int { didSet { defaults.set(intervalMinutes, forKey: "waterInterval"); settingsChanged() } }
    @Published var startHour: Int { didSet { defaults.set(startHour, forKey: "waterStartHour"); settingsChanged() } }
    @Published var endHour: Int { didSet { defaults.set(endHour, forKey: "waterEndHour"); settingsChanged() } }
    @Published private(set) var access: Access = .notAsked

    static let drinkAction = "WATER_DRANK"
    static let snoozeAction = "WATER_SNOOZE"
    static let category = "WATER_REMINDER"
    private static let idPrefix = "water-"

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    /// Supplies today's glasses so the reminder text is current and stops once the goal is met.
    var progress: () -> (glasses: Int, goal: Int) = { (0, 8) }

    init() {
        let d = UserDefaults.standard
        enabled = d.object(forKey: "waterRemindersOn") as? Bool ?? false
        intervalMinutes = d.object(forKey: "waterInterval") as? Int ?? 90
        startHour = d.object(forKey: "waterStartHour") as? Int ?? 8
        endHour = d.object(forKey: "waterEndHour") as? Int ?? 22
        registerCategory()
        Task { await refreshAccess() }
    }

    private func registerCategory() {
        let drink = UNNotificationAction(identifier: Self.drinkAction, title: "Drank a glass 💧", options: [])
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: "Remind me in 30 min", options: [])
        let cat = UNNotificationCategory(identifier: Self.category, actions: [drink, snooze],
                                         intentIdentifiers: [], options: [])
        center.setNotificationCategories([cat])
    }

    func refreshAccess() async {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: access = .allowed
        case .denied: access = .denied
        default: access = .notAsked
        }
    }

    /// Turns reminders on, asking for notification permission if needed.
    func turnOn() async {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshAccess()
        enabled = granted
    }

    private func settingsChanged() {
        reschedule()
    }

    /// Rebuilds the pending reminders: the rest of today (only while under the goal) and the next two days.
    func reschedule() {
        let (glasses, goal) = progress()
        let enabled = self.enabled
        let interval = max(30, intervalMinutes)
        let startHour = self.startHour
        let endHour = max(self.startHour + 1, self.endHour)
        Task {
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers:
                pending.map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) })
            guard enabled else { return }

            let cal = Calendar.current
            let now = Date()
            for dayOffset in 0..<3 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: now)),
                      let windowStart = cal.date(bySettingHour: startHour, minute: 0, second: 0, of: day),
                      let windowEnd = cal.date(bySettingHour: min(endHour, 23), minute: endHour >= 24 ? 59 : 0, second: 0, of: day)
                else { continue }
                if dayOffset == 0 && glasses >= goal { continue }  // goal met today: no more nagging
                var time = windowStart
                var index = 0
                while time <= windowEnd {
                    if time > now.addingTimeInterval(60) {
                        let body: String
                        if dayOffset == 0 {
                            body = "You've had \(glasses) of \(goal) glasses today. A glass now keeps you on track."
                        } else if index == 0 {
                            body = "Start your day hydrated: aim for \(goal) glasses today."
                        } else {
                            body = "Time for a glass of water to stay hydrated."
                        }
                        add(id: "\(Self.idPrefix)\(dayOffset)-\(index)", at: time, body: body)
                    }
                    index += 1
                    time = time.addingTimeInterval(TimeInterval(interval * 60))
                }
            }
        }
    }

    private var watcher: AnyCancellable?
    private var lastGlasses: Int?

    /// Re-plans reminders whenever the glasses count changes (so the text stays right and they stop at the goal).
    func observe(_ store: WorkoutStore) {
        watcher = store.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                let g = store.waterGlasses
                if g != self.lastGlasses {
                    self.lastGlasses = g
                    self.reschedule()
                }
            }
    }

    func snooze() {
        add(id: "\(Self.idPrefix)snooze", at: Date().addingTimeInterval(30 * 60),
            body: "Snoozed reminder: time for that glass of water.")
    }

    private func add(id: String, at date: Date, body: String) {
        let content = UNMutableNotificationContent()
        content.title = "Stay hydrated 💧"
        content.body = body
        content.sound = .default
        content.categoryIdentifier = Self.category
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        center.add(request)
    }
}

/// Owns the long-lived models so notification actions can reach them even when the app
/// is woken in the background.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let store = WorkoutStore()
    let reminders = WaterReminders()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        reminders.progress = { [weak store] in (store?.waterGlasses ?? 0, store?.waterGoal ?? 8) }
        reminders.observe(store)
        reminders.reschedule()
        return true
    }

    // Show reminders even while FitTrack is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let aboutRoute = response.notification.request.identifier == RouteTracker.alertID
        await MainActor.run {
            switch action {
            case WaterReminders.drinkAction:
                store.changeWater(1)
                reminders.reschedule()
            case WaterReminders.snoozeAction:
                reminders.snooze()
            default:
                store.selectedTab = aboutRoute ? 2 : 0
            }
        }
    }
}

/// Reminder settings shown from the Hydration card.
struct WaterReminderSheet: View {
    @EnvironmentObject var reminders: WaterReminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(overline: "Hydration", title: "Water reminders")
                    .padding(.top, 24)

                PremiumCard(glow: Ink.aqua, padding: 16, radius: 20) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "bell.badge.fill", tint: Ink.aqua, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remind me to drink")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                            Text(reminders.enabled ? "On · every \(intervalLabel(reminders.intervalMinutes))" : "Off")
                                .font(.bodySmall)
                                .foregroundStyle(Ink.text2)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { reminders.enabled }, set: { on in
                            if on { Task { await reminders.turnOn() } } else { reminders.enabled = false }
                        }))
                        .labelsHidden()
                        .tint(Ink.aqua)
                    }
                }

                if reminders.access == .denied {
                    Text("Notifications are off for FitTrack. Turn them on in Settings to get reminders.")
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                    OutlineButton(title: "Open Settings", symbol: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Overline("Every")
                    PillPicker(options: [60, 90, 120, 180], selection: $reminders.intervalMinutes, height: 38) {
                        intervalLabel($0)
                    }
                }

                PremiumCard(padding: 16, radius: 20) {
                    hourRow("From", value: $reminders.startHour, range: 5...12)
                    HairlineDivider()
                    hourRow("Until", value: $reminders.endHour, range: 17...23)
                }

                Text("Reminders stop for the day once you reach your glasses goal. Tap \"Drank a glass\" on a reminder to log it without opening the app.")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text3)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .task { await reminders.refreshAccess() }
    }

    private func intervalLabel(_ m: Int) -> String {
        m % 60 == 0 ? "\(m / 60) h" : String(format: "%.1f h", Double(m) / 60)
    }

    private func hourRow(_ label: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(label)
                .font(.titleMedium)
                .foregroundStyle(Ink.text)
            Spacer()
            RoundIconButton(symbol: "minus", size: 38, enabled: value.wrappedValue > range.lowerBound) {
                value.wrappedValue -= 1
            }
            Text(hourText(value.wrappedValue))
                .font(.labelLarge.monospacedDigit())
                .foregroundStyle(Ink.text)
                .frame(width: 86)
            RoundIconButton(symbol: "plus", size: 38, enabled: value.wrappedValue < range.upperBound) {
                value.wrappedValue += 1
            }
        }
        .padding(.vertical, 8)
    }

    private func hourText(_ h: Int) -> String {
        let date = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
