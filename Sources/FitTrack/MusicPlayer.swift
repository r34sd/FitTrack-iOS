import AVFoundation
import MediaPlayer
import StoreKit
import SwiftUI

/// A song found in Apple's public catalog (iTunes Search API, no account needed).
struct CatalogTrack: Codable {
    let trackId: Int
    let trackName: String
    let artistName: String
    let previewUrl: String?
    let artworkUrl100: String?
}

private struct SearchResponse: Decodable {
    let results: [CatalogTrack]
}

/// Plays playlists inside the app:
/// - full songs from YouTube's official embedded player (default, free),
/// - full songs through Apple Music when the user subscribes and allows access,
/// - otherwise Apple's free 30-second previews.
@MainActor
final class MusicPlayer: ObservableObject {
    enum Mode { case unknown, youtube, fullSongs, previews, local }

    /// The user's own songs being played, by URL, and the cover art last shown.
    private var localSongs: [URL: LocalSong] = [:]
    private var lastCover: (url: URL, image: UIImage?)?

    // MARK: My Music (the user's own files: full songs, plays with the screen locked)

    func playLocal(_ songs: [LocalSong], at start: Int = 0, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        stopEverything()
        localSongs = Dictionary(songs.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        lastCover = nil
        var tracks = songs.map { Track(title: $0.title, artist: $0.artist, fileURL: $0.url) }
        var startIndex = min(max(start, 0), tracks.count - 1)
        if shuffled {
            tracks.shuffle()
            startIndex = 0
        }
        playlist = Playlist(id: "my-music", name: "My Music", subtitle: "Your songs", tempo: "Your mix",
                            symbol: "music.note.house.fill", colors: [.indigo, .purple],
                            searchQuery: "", tracks: tracks)
        message = nil
        mode = .local
        playFile(at: startIndex)
    }

    func isCurrentFile(_ url: URL) -> Bool {
        mode == .local && current?.fileURL == url
    }

    func localImage(for track: Track) -> UIImage? {
        guard let url = track.fileURL else { return nil }
        if let lastCover, lastCover.url == url { return lastCover.image }
        let image = localSongs[url]?.cover
        lastCover = (url, image)
        return image
    }

    @Published private(set) var mode: Mode = .unknown
    @Published var source: MusicSource {
        didSet { UserDefaults.standard.set(source.rawValue, forKey: "musicSource") }
    }
    /// Whether the YouTube player is shown full screen (otherwise docked above the tabs).
    @Published var videoExpanded = false
    let youtube = YouTubeController()
    @Published private(set) var playlist: Playlist?
    @Published private(set) var index = 0
    @Published private(set) var isPlaying = false {
        didSet { updateScreenLock() }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var catalog: [String: CatalogTrack] = [:]
    @Published var message: String?

    private let cloud = SKCloudServiceController()
    private var systemPlayer: MPMusicPlayerApplicationController?
    private var avPlayer: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var ticker: Timer?
    private var authStatus: SKCloudServiceAuthorizationStatus = SKCloudServiceController.authorizationStatus()
    private var country = (Locale.current.region?.identifier ?? "US").lowercased()

    init() {
        source = MusicSource(rawValue: UserDefaults.standard.string(forKey: "musicSource") ?? "") ?? .youtube
        setupRemoteCommands()
        loadCache()
        youtube.onEvent = { [weak self] event in self?.handleYouTube(event) }
    }

    // MARK: YouTube

    /// YouTube's embedded player can't play with the screen locked (its rules forbid background play),
    /// so while a YouTube song is playing the phone is kept from auto-locking. Normal auto-lock
    /// returns as soon as playback pauses or stops.
    private func updateScreenLock() {
        UIApplication.shared.isIdleTimerDisabled = (mode == .youtube && isPlaying)
    }

    private func playYouTube(at i: Int) {
        guard let p = playlist, p.tracks.indices.contains(i) else { return }
        index = i
        guard let id = p.tracks[i].youtubeID else {
            if i + 1 < p.tracks.count { playYouTube(at: i + 1) }
            return
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        elapsed = 0
        duration = 0
        isLoading = true
        youtube.load(videoID: id)
    }

    private func handleYouTube(_ event: YouTubeController.Event) {
        guard mode == .youtube else { return }
        switch event {
        case .ready:
            break
        case .state(let state):
            switch state {
            case 0: next()                     // ended
            case 1: isPlaying = true; isLoading = false
            case 2: isPlaying = false; isLoading = false
            case 3: isLoading = true           // buffering
            default: break
            }
        case .time(let t, let d):
            elapsed = t
            if d > 0 { duration = d }
        case .error(let code):
            isLoading = false
            message = code == 101 || code == 150
                ? "That video can't be played inside apps, so it was skipped."
                : "Couldn't play that video, so it was skipped."
            next()
        }
    }

    // MARK: Lookup cache (Apple limits how often the public catalog can be searched)

    private var cacheURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("music-catalog-\(country).json")
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let saved = try? JSONDecoder().decode([String: CatalogTrack].self, from: data) else { return }
        catalog.merge(saved) { current, _ in current }
    }

    private func saveCache() {
        if let data = try? JSONEncoder().encode(catalog) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    // MARK: State for the UI

    var current: Track? {
        guard let p = playlist, p.tracks.indices.contains(index) else { return nil }
        return p.tracks[index]
    }

    var progressFraction: Double {
        duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
    }

    var modeNote: String {
        switch mode {
        case .youtube:
            return "Full songs from YouTube. Your screen stays on while music plays, because YouTube stops if the phone locks or you leave FitTrack."
        case .local:
            return "Playing your own music. It keeps playing with the screen locked."
        case .fullSongs:
            return "Playing full songs with Apple Music."
        case .previews where authStatus == .denied:
            return "Playing 30-second previews. To hear full songs, allow Apple Music access in Settings → FitTrack."
        case .previews:
            return "Playing 30-second previews. Full songs play here if you have an Apple Music subscription."
        case .unknown:
            return ""
        }
    }

    func artworkURL(for track: Track, size: Int) -> URL? {
        guard let s = catalog[track.id]?.artworkUrl100 else { return nil }
        return URL(string: s.replacingOccurrences(of: "100x100", with: "\(size)x\(size)"))
    }

    func isCurrent(_ track: Track) -> Bool {
        current == track
    }

    // MARK: Controls

    func play(_ list: Playlist, at start: Int = 0, shuffled: Bool = false) {
        Task { await begin(list, at: start, shuffled: shuffled) }
    }

    func togglePlay() {
        if isPlaying { pause() } else { resume() }
    }

    func resume() {
        switch mode {
        case .youtube: youtube.play()
        case .fullSongs: systemPlayer?.play()
        default: avPlayer?.play()
        }
        isPlaying = true
        updateNowPlayingInfo()
    }

    func pause() {
        switch mode {
        case .youtube: youtube.pause()
        case .fullSongs: systemPlayer?.pause()
        default: avPlayer?.pause()
        }
        isPlaying = false
        updateNowPlayingInfo()
    }

    func next() {
        guard let p = playlist else { return }
        if mode == .youtube {
            if index + 1 < p.tracks.count {
                playYouTube(at: index + 1)
            } else {
                youtube.pause()
                isPlaying = false
            }
        } else if mode == .fullSongs {
            systemPlayer?.skipToNextItem()
        } else if index + 1 < p.tracks.count {
            playFile(at: index + 1)
        } else {
            avPlayer?.pause()
            avPlayer?.seek(to: .zero)
            isPlaying = false
            elapsed = 0
        }
    }

    func previous() {
        if elapsed > 3 || index == 0 {
            seek(to: 0)
            return
        }
        if mode == .youtube {
            playYouTube(at: index - 1)
        } else if mode == .fullSongs {
            systemPlayer?.skipToPreviousItem()
        } else {
            playFile(at: index - 1)
        }
    }

    func seek(to seconds: Double) {
        if mode == .youtube {
            youtube.seek(to: seconds)
        } else if mode == .fullSongs {
            systemPlayer?.currentPlaybackTime = seconds
        } else {
            avPlayer?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        elapsed = seconds
        updateNowPlayingInfo()
    }

    func close() {
        stopEverything()
        playlist = nil
        videoExpanded = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Catalog lookups

    /// Looks up the playlist's songs (artwork, preview links, Apple Music IDs).
    func prefetch(_ list: Playlist) async {
        let missing = list.tracks.filter { catalog[$0.id] == nil }
        guard !missing.isEmpty else { return }
        let country = self.country
        await withTaskGroup(of: (String, CatalogTrack?).self) { group in
            for track in missing {
                group.addTask { (track.id, await Self.search(track, country: country)) }
            }
            for await (id, found) in group {
                if let found { catalog[id] = found }
            }
        }
        saveCache()
    }

    nonisolated private static func search(_ track: Track, country: String) async -> CatalogTrack? {
        let mainArtist = track.artist.components(separatedBy: " ft.").first ?? track.artist
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: "\(track.title) \(mainArtist)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "country", value: country),
        ]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else { return nil }

        return bestMatch(for: track, mainArtist: mainArtist, in: response.results)
    }

    /// Picks the original recording: artist and title must match; remixes, live and karaoke versions rank lower.
    /// Returns nil rather than a wrong song.
    nonisolated private static func bestMatch(for track: Track, mainArtist: String, in results: [CatalogTrack]) -> CatalogTrack? {
        func norm(_ s: String) -> String {
            s.lowercased()
                .replacingOccurrences(of: "\u{2019}", with: "'")
                .replacingOccurrences(of: "\u{2018}", with: "'")
                .trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
        }
        let title = norm(track.title)
        // Most distinctive word of the artist ("The Black Eyed Peas" -> "black"), never "the".
        let artistWords: [String] = norm(mainArtist).split(separator: " ").map { String($0) }
        var artistWord = ""
        for word in artistWords where word != "the" && word.count > artistWord.count {
            artistWord = word
        }
        let unwanted = ["remix", "mix)", "live", "karaoke", "instrumental", "cover", "sped up", "slowed", "acoustic", "tribute", "originals"]

        var best: (score: Int, track: CatalogTrack)?
        for r in results where r.previewUrl != nil {
            let name = norm(r.trackName)
            guard norm(r.artistName).contains(artistWord) else { continue }
            var score: Int
            if name == title {
                score = 10
            } else if name.hasPrefix(title) {
                score = 6
            } else {
                continue
            }
            if unwanted.contains(where: { name.contains($0) && !title.contains($0) }) { score -= 5 }
            if best == nil || score > best!.score { best = (score, r) }
        }
        return best?.track
    }

    // MARK: Starting playback

    private func begin(_ list: Playlist, at start: Int, shuffled: Bool) async {
        stopEverything()
        var queue = list
        var startIndex = start
        if shuffled {
            queue = list.withTracks(list.tracks.shuffled())
            startIndex = 0
        }
        playlist = queue
        index = startIndex
        message = nil

        if source == .youtube {
            mode = .youtube
            playYouTube(at: startIndex)   // loading state is cleared by the player's events
            await prefetch(queue)         // album artwork for the lists
            return
        }

        isLoading = true
        defer { isLoading = false }

        if mode == .unknown || mode == .youtube || mode == .local {
            mode = await determineMode()
        }
        await prefetch(queue)

        if mode == .fullSongs {
            await startFullSongs()
        } else {
            playFile(at: startIndex)
        }
    }

    private func determineMode() async -> Mode {
        authStatus = await withCheckedContinuation { cont in
            SKCloudServiceController.requestAuthorization { cont.resume(returning: $0) }
        }
        guard authStatus == .authorized else { return .previews }

        let caps: SKCloudServiceCapability = await withCheckedContinuation { cont in
            cloud.requestCapabilities { caps, _ in cont.resume(returning: caps) }
        }
        guard caps.contains(.musicCatalogPlayback) else { return .previews }

        // Use the Apple Music storefront so song IDs match the subscription's country.
        let storefront: String? = await withCheckedContinuation { cont in
            cloud.requestStorefrontCountryCode { code, _ in cont.resume(returning: code) }
        }
        if let storefront, storefront.lowercased() != country {
            country = storefront.lowercased()
            catalog = [:]
            loadCache()
        }
        return .fullSongs
    }

    private func startFullSongs() async {
        guard let p = playlist else { return }
        let ids = p.tracks.compactMap { catalog[$0.id].map { String($0.trackId) } }
        guard !ids.isEmpty else {
            message = "Couldn't find these songs. Check your internet connection."
            return
        }
        let player = systemPlayer ?? MPMusicPlayerController.applicationQueuePlayer
        if systemPlayer == nil {
            systemPlayer = player
            player.beginGeneratingPlaybackNotifications()
            let nc = NotificationCenter.default
            nc.addObserver(forName: .MPMusicPlayerControllerNowPlayingItemDidChange, object: player, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.syncFromSystemPlayer() }
            }
            nc.addObserver(forName: .MPMusicPlayerControllerPlaybackStateDidChange, object: player, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.syncFromSystemPlayer() }
            }
        }
        let descriptor = MPMusicPlayerStoreQueueDescriptor(storeIDs: ids)
        if let current, let id = catalog[current.id]?.trackId {
            descriptor.startItemID = String(id)
        }
        player.setQueue(with: descriptor)

        let error: Error? = await withCheckedContinuation { cont in
            player.prepareToPlay { cont.resume(returning: $0) }
        }
        if error != nil {
            // Fall back to previews if Apple Music refuses (e.g. songs not in this country).
            mode = .previews
            message = "Apple Music couldn't play this playlist, so previews are playing instead."
            playFile(at: index)
            return
        }
        player.play()
        isPlaying = true
        startTicker()
    }

    private func syncFromSystemPlayer() {
        guard mode == .fullSongs, let player = systemPlayer, let p = playlist else { return }
        if let storeID = player.nowPlayingItem?.playbackStoreID,
           let i = p.tracks.firstIndex(where: { catalog[$0.id].map { String($0.trackId) } == storeID }) {
            index = i
        }
        duration = player.nowPlayingItem?.playbackDuration ?? 0
        isPlaying = player.playbackState == .playing
    }

    private func playFile(at i: Int) {
        guard let p = playlist, p.tracks.indices.contains(i) else { return }
        index = i
        let track = p.tracks[i]
        let fileURL: URL? = mode == .local
            ? track.fileURL
            : catalog[track.id]?.previewUrl.flatMap { URL(string: $0) }
        guard let url = fileURL else {
            // Nothing to play for this song: skip to the next one.
            if i + 1 < p.tracks.count {
                playFile(at: i + 1)
            } else {
                isPlaying = false
                message = "Couldn't load songs. Check your internet connection."
            }
            return
        }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)

        let item = AVPlayerItem(url: url)
        let player = avPlayer ?? AVPlayer()
        avPlayer = player
        player.replaceCurrentItem(with: item)

        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.next() }
        }

        elapsed = 0
        duration = mode == .local ? 0 : 30   // real length arrives once the file is read
        player.play()
        isPlaying = true
        startTicker()
        updateNowPlayingInfo()
    }

    private func stopEverything() {
        avPlayer?.pause()
        avPlayer?.replaceCurrentItem(with: nil)
        systemPlayer?.stop()
        youtube.stop()
        ticker?.invalidate()
        ticker = nil
        isPlaying = false
        elapsed = 0
        duration = 0
    }

    // MARK: Progress

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        if mode == .youtube { return }  // YouTube reports its own progress
        if mode == .fullSongs, let player = systemPlayer {
            let t = player.currentPlaybackTime
            elapsed = t.isFinite ? t : 0
            duration = player.nowPlayingItem?.playbackDuration ?? duration
            isPlaying = player.playbackState == .playing
        } else if let player = avPlayer {
            let t = player.currentTime().seconds
            elapsed = t.isFinite ? t : 0
            if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0, d != duration {
                duration = d
                updateNowPlayingInfo()   // so the Lock Screen shows the right length
            }
        }
    }

    // MARK: Lock screen & Control Center (previews; Apple Music handles its own)

    private func updateNowPlayingInfo() {
        guard mode == .previews || mode == .local, let track = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: playlist?.name ?? "FitTrack",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let image = localImage(for: track) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        rc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlay() }
            return .success
        }
        rc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        rc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
    }
}

// MARK: - Player views

struct ArtworkView: View {
    let url: URL?
    let colors: [Color]
    let size: CGFloat
    /// Cover art embedded in the user's own song file, used instead of `url`.
    var image: UIImage? = nil

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                AsyncImage(url: url) { loaded in
                    loaded.resizable().scaledToFill()
                } placeholder: {
                    placeholder
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16))
    }

    private var placeholder: some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "music.note").foregroundStyle(.white).font(.system(size: size * 0.35)))
    }
}

/// Shared by every screen's mini player and the floating bubble.
enum MiniPlayerPrefs {
    static let collapsedKey = "miniPlayerCollapsed"
}

struct MiniPlayer: View {
    @EnvironmentObject var player: MusicPlayer
    @State private var showFull = false
    @AppStorage(MiniPlayerPrefs.collapsedKey) private var collapsed = false

    var body: some View {
        if player.mode == .youtube && player.current != nil {
            // The YouTube dock is drawn over the tabs by ContentView; keep room for it here.
            Color.clear.frame(height: YouTubeDock.miniHeight + 8)
        } else if collapsed {
            // Hidden: the small bubble from MiniPlayerBubble stands in, taking no space.
            EmptyView()
        } else if let track = player.current {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkView(url: player.artworkURL(for: track, size: 120),
                                colors: player.playlist?.colors ?? Brand.ember, size: 42,
                                image: player.localImage(for: track))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                        Text(player.mode == .previews ? "\(track.artist) · Preview" : track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if player.isLoading {
                        ProgressView()
                    } else {
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title2)
                                .frame(width: 36, height: 36)
                        }
                        Button { player.next() } label: {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                                .frame(width: 36, height: 36)
                        }
                    }
                    Button {
                        withAnimation(.spring(response: 0.3)) { collapsed = true }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 36)
                    }
                    .accessibilityLabel("Hide player")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

                ProgressView(value: player.progressFraction)
                    .tint(Ink.ember)
            }
            .foregroundStyle(Ink.text)
            .background(Ink.raised)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.hairlineBright, lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
            .onTapGesture { showFull = true }
            // Swipe the bar down to hide it.
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                if value.translation.height > 30 {
                    withAnimation(.spring(response: 0.3)) { collapsed = true }
                }
            })
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .sheet(isPresented: $showFull) { NowPlayingView() }
        }
    }
}

/// A small floating bubble shown while the mini player is hidden. It sits in a
/// corner over the content instead of pushing the screen up. Tap to bring the
/// player back; long-press for play/pause and skip.
struct MiniPlayerBubble: View {
    @EnvironmentObject var player: MusicPlayer
    @AppStorage(MiniPlayerPrefs.collapsedKey) private var collapsed = false
    private let size: CGFloat = 46

    var body: some View {
        if collapsed, player.mode != .youtube, let track = player.current {
            ZStack {
                ArtworkView(url: player.artworkURL(for: track, size: 120),
                            colors: player.playlist?.colors ?? Brand.ember, size: size,
                            image: player.localImage(for: track))
                    .clipShape(Circle())
                    .opacity(player.isPlaying ? 1 : 0.6)
                Circle()
                    .trim(from: 0, to: player.progressFraction)
                    .stroke(Ink.ember, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size + 6, height: size + 6)
                if !player.isPlaying {
                    Image(systemName: "pause.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                }
            }
            .frame(width: size + 8, height: size + 8)
            .background(Circle().fill(Ink.raised))
            .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
            .contentShape(Circle())
            .onTapGesture { withAnimation(.spring(response: 0.3)) { collapsed = false } }
            .contextMenu {
                Button { player.togglePlay() } label: {
                    Label(player.isPlaying ? "Pause" : "Play",
                          systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                }
                Button { player.next() } label: { Label("Next", systemImage: "forward.fill") }
                Button { withAnimation { collapsed = false } } label: {
                    Label("Show player", systemImage: "chevron.up")
                }
            }
            .padding(.trailing, 14)
            .padding(.bottom, 10)
            .transition(.scale.combined(with: .opacity))
            .accessibilityLabel("Now playing: \(track.title). Tap to show player.")
        }
    }
}

struct NowPlayingView: View {
    @EnvironmentObject var player: MusicPlayer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 22) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.title3.bold())
                }
                Spacer()
                Text(player.playlist?.name ?? "")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    player.close()
                    dismiss()
                } label: {
                    Image(systemName: "xmark").font(.title3.bold())
                }
            }
            .foregroundStyle(.primary)
            .padding(.top, 16)

            Spacer(minLength: 0)

            if let track = player.current {
                ArtworkView(url: player.artworkURL(for: track, size: 600),
                            colors: player.playlist?.colors ?? Brand.ember, size: 290,
                            image: player.localImage(for: track))
                    .shadow(color: .black.opacity(0.25), radius: 18, y: 8)

                VStack(spacing: 4) {
                    Text(track.title)
                        .font(.title2.bold())
                    Text(track.artist)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)

                VStack(spacing: 4) {
                    Slider(value: Binding(get: { player.elapsed }, set: { player.seek(to: $0) }),
                           in: 0...max(player.duration, 1))
                        .tint(Ink.ember)
                    HStack {
                        Text(durationString(player.elapsed))
                        Spacer()
                        Text("-" + durationString(max(0, player.duration - player.elapsed)))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 48) {
                    Button { player.previous() } label: {
                        Image(systemName: "backward.fill").font(.title)
                    }
                    Button { player.togglePlay() } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 76))
                            .foregroundStyle(LinearGradient(colors: Brand.ember, startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.title)
                    }
                }
                .foregroundStyle(.primary)

                Text(player.modeNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("Nothing playing")
                    .foregroundStyle(.secondary)
            }

            if let message = player.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .foregroundStyle(Ink.text)
        .background(Ink.bg.ignoresSafeArea())
    }
}

extension View {
    /// Shows the mini player above the tab bar while music is playing.
    func withMiniPlayer() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
    }
}
