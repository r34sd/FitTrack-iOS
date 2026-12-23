import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var library: MusicLibrary
    @EnvironmentObject var player: MusicPlayer

    var body: some View {
        tabs
            // A song file shared to FitTrack from another app ("Share → FitTrack").
            .onOpenURL { url in
                Task { await library.receiveShared(url) }
            }
            .alert("Added to My Music",
                   isPresented: Binding(get: { library.sharedSong != nil }, set: { if !$0 { library.sharedSong = nil } }),
                   presenting: library.sharedSong) { song in
                Button("Play Now") {
                    if let i = library.songs.firstIndex(where: { $0.url == song.url }) {
                        player.playLocal(library.songs, at: i)
                    }
                    library.sharedSong = nil
                }
                Button("Later", role: .cancel) { library.sharedSong = nil }
            } message: { song in
                Text("\"\(song.title)\" by \(song.artist) is saved in FitTrack and plays with the screen locked.")
            }
            .alert(library.shareProblem ?? "",
                   isPresented: Binding(get: { library.shareProblem != nil }, set: { if !$0 { library.shareProblem = nil } })) {
                Button("OK") { library.shareProblem = nil }
            }
    }

    @State private var keyboardShown = false
    @AppStorage(MiniPlayerPrefs.collapsedKey) private var miniPlayerCollapsed = false

    private let items = [
        TabItem(label: "Today", symbol: "house.fill"),
        TabItem(label: "Workouts", symbol: "dumbbell.fill"),
        TabItem(label: "Routes", symbol: "map.fill"),
        TabItem(label: "Timer", symbol: "timer"),
        TabItem(label: "Music", symbol: "music.note"),
        TabItem(label: "You", symbol: "person.crop.circle.fill"),
    ]

    private var tabs: some View {
        ZStack {
            // Every screen stays alive so scroll position and navigation survive tab switches;
            // only the selected one is visible (cross-fade like the Android app).
            screen(0) { TodayView() }
            screen(1) { WorkoutView() }
            screen(2) { RoutesView() }
            screen(3) { TimerScreen() }
            screen(4) { MusicView() }
            screen(5) { ProgressScreen() }
        }
        .animation(.easeInOut(duration: 0.22), value: store.selectedTab)
        .overlay(alignment: .bottom) { YouTubeDock() }
        .overlay(alignment: .bottomTrailing) { MiniPlayerBubble() }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastView(toast: toast) { store.toast = nil }
                    .padding(.bottom, player.current != nil && !(miniPlayerCollapsed && player.mode != .youtube) ? 84 : 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(4))
                        if store.toast?.id == toast.id {
                            withAnimation(.easeOut(duration: 0.25)) { store.toast = nil }
                        }
                    }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !keyboardShown {
                PremiumTabBar(selection: $store.selectedTab, items: items)
            }
        }
        .background(Ink.bg.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
    }

    private func screen<V: View>(_ index: Int, @ViewBuilder _ content: () -> V) -> some View {
        let selected = store.selectedTab == index
        return content()
            .withMiniPlayer()
            .opacity(selected ? 1 : 0)
            .allowsHitTesting(selected)
            .accessibilityHidden(!selected)
            .zIndex(selected ? 1 : 0)
    }
}
