import SwiftUI

@main
struct FitTrackApp: App {
    // The delegate owns the workout store and water reminders so notification
    // actions ("Drank a glass") work even when the app is woken in the background.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var player = MusicPlayer()
    @StateObject private var library = MusicLibrary()
    @StateObject private var motion = MotionTracker()
    @StateObject private var routes = RouteTracker()
    @StateObject private var auto = AutoTracker()
    @State private var widgets = WidgetBridge()
    @State private var liveActivity = LiveActivityController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appDelegate.store)
                .environmentObject(appDelegate.reminders)
                .environmentObject(player)
                .environmentObject(library)
                .environmentObject(motion)
                .environmentObject(routes)
                .environmentObject(auto)
                .preferredColorScheme(.dark)
                .tint(Ink.ember)
                .task {
                    // Only start the sensors on launch once the user has allowed them.
                    if motion.access == .allowed { motion.start() }
                    widgets.start(store: appDelegate.store, motion: motion, routes: routes)
                    liveActivity.start(store: appDelegate.store, motion: motion, routes: routes)
                    // The stamina test finishes itself at 12:00.
                    let store = appDelegate.store
                    routes.onAutoFinish = { [weak store] done in store?.logRoute(done) }
                    routes.onMessage = { [weak store] message in store?.show(Toast(message: message)) }
                    routes.restore()
                    auto.watch(motion: motion, routes: routes, store: store)
                    await auto.importHistory(into: store)
                    await library.reload()
                }
                .onChange(of: scenePhase) { _, phase in
                    // Pick up songs copied in over USB or the Files app while FitTrack was in the background.
                    if phase == .active {
                        motion.refresh()
                        appDelegate.reminders.reschedule()
                        Task {
                            await appDelegate.reminders.refreshAccess()
                            await auto.importHistory(into: appDelegate.store)
                            await library.reload()
                        }
                    } else if phase == .background {
                        widgets.write(store: appDelegate.store, motion: motion, routes: routes, force: true)
                    }
                }
        }
    }
}
