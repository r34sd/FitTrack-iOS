import SwiftUI

// MARK: - Models

enum MusicService: String, CaseIterable, Identifiable {
    case appleMusic = "Apple Music"
    case spotify = "Spotify"
    case youtubeMusic = "YouTube Music"

    var id: String { rawValue }

    /// A search link that opens in the service's app when it is installed.
    func searchURL(_ query: String) -> URL? {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        switch self {
        case .appleMusic: return URL(string: "https://music.apple.com/search?term=\(q)")
        case .spotify:
            let path = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? q
            return URL(string: "https://open.spotify.com/search/\(path)")
        case .youtubeMusic: return URL(string: "https://music.youtube.com/search?q=\(q)")
        }
    }
}

struct Track: Identifiable, Hashable {
    let title: String
    let artist: String
    /// Set for the user's own songs (My Music).
    var fileURL: URL? = nil
    var id: String { fileURL?.lastPathComponent ?? (title + "|" + artist) }
    var query: String { "\(title) \(artist)" }
    var youtubeID: String? { Track.youtubeIDs[id] }

    /// Official (or label/artist channel) YouTube videos, checked to exist and allow embedding.
    /// Re-check with scripts/check-youtube.py.
    static let youtubeIDs: [String: String] = [
        "Levitating|Dua Lipa": "TUVcZfQe-Kw",
        "Uptown Funk|Mark Ronson ft. Bruno Mars": "OPf0YbXqDm0",
        "Can't Stop the Feeling!|Justin Timberlake": "ru0K8uYEZWw",
        "Good as Hell|Lizzo": "SmbmeOgWsqE",
        "Dynamite|BTS": "gdZLi9oWNZg",
        "Happy|Pharrell Williams": "ZbZSe6N_BXs",
        "Till I Collapse|Eminem": "Obim8BYGnOE",
        "Lose Yourself|Eminem": "xFYQQPAOz7Y",
        "X Gon' Give It to Ya|DMX": "fGx6K90TmCI",
        "HUMBLE.|Kendrick Lamar": "tvTRZJ-4EyI",
        "Remember the Name|Fort Minor": "VDvr08sCPOc",
        "Power|Kanye West": "L53gjP-TtGE",
        "Seven Nation Army|The White Stripes": "0J2QdDbelmY",
        "Blinding Lights|The Weeknd": "4NRXx6U8ABQ",
        "Titanium|David Guetta ft. Sia": "JRfuAukYTKg",
        "Don't Start Now|Dua Lipa": "oygrmJFKYZY",
        "Stronger|Kanye West": "PsO6ZnUZI0g",
        "Pump It|The Black Eyed Peas": "ZaI2IlHwmgQ",
        "Wake Me Up|Avicii": "IcrbM1l_BoI",
        "Eye of the Tiger|Survivor": "btPJPFnesV4",
        "Thunderstruck|AC/DC": "v2AC41dglnM",
        "Believer|Imagine Dragons": "7wtfhZwyrcc",
        "Enter Sandman|Metallica": "CD-E-LDc384",
        "The Pretender|Foo Fighters": "SBjQ9tuuTJQ",
        "Stronger|Kelly Clarkson": "Xn676-fLq7I",
        "Weightless|Marconi Union": "UfcAVejslrU",
        "Fix You|Coldplay": "k4V3Mo61fJM",
        "Sunset Lover|Petit Biscuit": "wuCK-oiE3rM",
        "Let Her Go|Passenger": "RBumgq5yVrA",
        "Breathe Me|Sia": "ghPcYqn0p4Y",
    ]
}

enum MusicSource: String, CaseIterable, Identifiable {
    case youtube = "YouTube"
    case appleMusic = "Apple Music"
    var id: String { rawValue }

    var detail: String {
        switch self {
        case .youtube: return "Full songs, free. Keeps your screen on while playing, since YouTube can't play with it locked."
        case .appleMusic: return "Plays with the screen locked. Full songs with a subscription, otherwise 30-second previews."
        }
    }
}

struct Playlist: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let tempo: String
    let symbol: String
    let colors: [Color]
    let searchQuery: String
    let tracks: [Track]

    static func == (a: Playlist, b: Playlist) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func withTracks(_ newTracks: [Track]) -> Playlist {
        Playlist(id: id, name: name, subtitle: subtitle, tempo: tempo, symbol: symbol,
                 colors: colors, searchQuery: searchQuery, tracks: newTracks)
    }
}

extension Playlist {
    static let warmUp = Playlist(
        id: "warmup", name: "Warm-Up", subtitle: "Feel-good tracks to get moving",
        tempo: "Easy pace", symbol: "sun.max.fill", colors: Brand.gold,
        searchQuery: "warm up workout",
        tracks: [
            Track(title: "Levitating", artist: "Dua Lipa"),
            Track(title: "Uptown Funk", artist: "Mark Ronson ft. Bruno Mars"),
            Track(title: "Can't Stop the Feeling!", artist: "Justin Timberlake"),
            Track(title: "Good as Hell", artist: "Lizzo"),
            Track(title: "Dynamite", artist: "BTS"),
            Track(title: "Happy", artist: "Pharrell Williams"),
        ])

    static let heavyLifting = Playlist(
        id: "lifting", name: "Heavy Lifting", subtitle: "Hard-hitting hip-hop for big sets",
        tempo: "Steady & heavy", symbol: "dumbbell.fill", colors: Brand.ember,
        searchQuery: "beast mode workout",
        tracks: [
            Track(title: "Till I Collapse", artist: "Eminem"),
            Track(title: "Lose Yourself", artist: "Eminem"),
            Track(title: "X Gon' Give It to Ya", artist: "DMX"),
            Track(title: "HUMBLE.", artist: "Kendrick Lamar"),
            Track(title: "Remember the Name", artist: "Fort Minor"),
            Track(title: "Power", artist: "Kanye West"),
            Track(title: "Seven Nation Army", artist: "The White Stripes"),
        ])

    static let cardio = Playlist(
        id: "cardio", name: "Cardio & HIIT", subtitle: "Fast beats to keep your pace up",
        tempo: "High tempo", symbol: "figure.run", colors: [Color(hex: 0xFF3D71), Color(hex: 0xB04BFF)],
        searchQuery: "cardio running workout",
        tracks: [
            Track(title: "Blinding Lights", artist: "The Weeknd"),
            Track(title: "Titanium", artist: "David Guetta ft. Sia"),
            Track(title: "Don't Start Now", artist: "Dua Lipa"),
            Track(title: "Stronger", artist: "Kanye West"),
            Track(title: "Pump It", artist: "The Black Eyed Peas"),
            Track(title: "Wake Me Up", artist: "Avicii"),
        ])

    static let rock = Playlist(
        id: "rock", name: "Rock Power", subtitle: "Guitar anthems for personal records",
        tempo: "Driving", symbol: "bolt.fill", colors: [Color(hex: 0x6E6E7A), Color(hex: 0x282831)],
        searchQuery: "rock workout",
        tracks: [
            Track(title: "Eye of the Tiger", artist: "Survivor"),
            Track(title: "Thunderstruck", artist: "AC/DC"),
            Track(title: "Believer", artist: "Imagine Dragons"),
            Track(title: "Enter Sandman", artist: "Metallica"),
            Track(title: "The Pretender", artist: "Foo Fighters"),
            Track(title: "Stronger", artist: "Kelly Clarkson"),
        ])

    static let coolDown = Playlist(
        id: "cooldown", name: "Cool-Down", subtitle: "Slow it down and stretch",
        tempo: "Calm", symbol: "leaf.fill", colors: Brand.aqua,
        searchQuery: "cool down stretching",
        tracks: [
            Track(title: "Weightless", artist: "Marconi Union"),
            Track(title: "Fix You", artist: "Coldplay"),
            Track(title: "Sunset Lover", artist: "Petit Biscuit"),
            Track(title: "Let Her Go", artist: "Passenger"),
            Track(title: "Breathe Me", artist: "Sia"),
        ])

    static let all: [Playlist] = [warmUp, heavyLifting, cardio, rock, coolDown]
}

extension WorkoutStore {
    /// Picks a playlist that fits what you're doing right now.
    var recommendedPlaylist: Playlist {
        if let w = active {
            if w.exercises.isEmpty { return .warmUp }
            let cardioCount = w.exercises.filter { $0.muscle == .cardio }.count
            return cardioCount * 2 >= w.exercises.count ? .cardio : .heavyLifting
        }
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<9: return .warmUp
        case 21..<24, 0..<5: return .coolDown
        default: return .heavyLifting
        }
    }

    var recommendationReason: String {
        if let w = active {
            if w.exercises.isEmpty { return "Get warmed up while you pick exercises" }
            return recommendedPlaylist == .cardio ? "Matches your cardio session" : "Matches your strength session"
        }
        switch recommendedPlaylist {
        case .warmUp: return "Perfect for an early session"
        case .coolDown: return "Wind down after a long day"
        default: return "Ready for a strong workout"
        }
    }
}

// MARK: - Views

struct MusicView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var player: MusicPlayer

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(overline: "Soundtracks", title: "Music")
                        .padding(.bottom, 2)

                    VStack(alignment: .leading, spacing: 8) {
                        PillPicker(options: MusicSource.allCases, selection: $player.source, height: 36) { $0.rawValue }
                        Text(player.source.detail)
                            .font(.labelMedium)
                            .foregroundStyle(Ink.text3)
                            .padding(.horizontal, 6)
                    }

                    MyMusicCard()

                    Overline("Recommended for you")
                        .padding(.top, 8)
                    NavigationLink(value: store.recommendedPlaylist) {
                        PlaylistCard(playlist: store.recommendedPlaylist, reason: store.recommendationReason, large: true)
                    }
                    .buttonStyle(PressableStyle())

                    Overline("All playlists")
                        .padding(.top, 8)
                    ForEach(Playlist.all) { p in
                        NavigationLink(value: p) {
                            PlaylistCard(playlist: p, reason: nil, large: false)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .inkScreen()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Playlist.self) { PlaylistDetail(playlist: $0) }
        }
    }
}

struct PlaylistCard: View {
    let playlist: Playlist
    let reason: String?
    let large: Bool

    var body: some View {
        PremiumCard(glow: large ? playlist.colors.first : nil, padding: 14, radius: 24) {
            HStack(spacing: 14) {
                Image(systemName: playlist.symbol)
                    .font(.system(size: large ? 30 : 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: large ? 72 : 52, height: large ? 72 : 52)
                    .background(LinearGradient(colors: playlist.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: large ? 18 : 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(playlist.name)
                        .font(large ? .titleLarge : .titleMedium)
                        .foregroundStyle(Ink.text)
                    Text(reason ?? playlist.subtitle)
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                        .lineLimit(2)
                    Text("\(playlist.tracks.count) songs · \(playlist.tempo)")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text3)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Ink.text3)
            }
        }
        .contentShape(Rectangle())
    }
}

struct PlaylistDetail: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var player: MusicPlayer
    @Environment(\.openURL) private var openURL
    let playlist: Playlist

    private var isThisPlaying: Bool {
        player.playlist?.id == playlist.id && player.isPlaying
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 14) {
                    Image(systemName: playlist.symbol)
                        .font(.system(size: 44))
                        .foregroundStyle(.white)
                        .frame(width: 110, height: 110)
                        .background(LinearGradient(colors: playlist.colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 22))
                    Text(playlist.subtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(Ink.text2)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        GradientButton(title: isThisPlaying ? "Pause" : "Play",
                                       symbol: isThisPlaying ? "pause.fill" : "play.fill") {
                            if player.playlist?.id == playlist.id {
                                player.togglePlay()
                            } else {
                                player.play(playlist)
                            }
                        }
                        OutlineButton(title: "Shuffle", symbol: "shuffle") {
                            player.play(playlist, shuffled: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            Section {
                ForEach(Array(playlist.tracks.enumerated()), id: \.element.id) { index, track in
                    Button {
                        player.play(playlist, at: index)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(url: player.artworkURL(for: track, size: 120), colors: playlist.colors, size: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .foregroundStyle(player.isCurrent(track) ? Ink.ember : Ink.text)
                                    .fontWeight(player.isCurrent(track) ? .semibold : .medium)
                                Text(track.artist)
                                    .font(.bodySmall)
                                    .foregroundStyle(Ink.text2)
                            }
                            Spacer()
                            if player.isCurrent(track) && player.isPlaying {
                                Image(systemName: "speaker.wave.2.fill")
                                    .foregroundStyle(Ink.ember)
                                    .symbolEffect(.variableColor.iterative, isActive: true)
                            }
                        }
                    }
                    .contextMenu {
                        Button {
                            open(track.query)
                        } label: {
                            Label("Open in \(store.musicService.rawValue)", systemImage: "arrow.up.forward.app")
                        }
                    }
                }
            } header: {
                Overline("Songs")
            } footer: {
                Text("Tap a song to play it here. Press and hold a song to open it in \(store.musicService.rawValue).")
                    .foregroundStyle(Ink.text3)
            }
            .listRowBackground(Ink.card)

            Section {
                Picker("Music app", selection: $store.musicService) {
                    ForEach(MusicService.allCases) { Text($0.rawValue).tag($0) }
                }
                Button {
                    open(playlist.searchQuery + " playlist")
                } label: {
                    Label("Find similar playlists in \(store.musicService.rawValue)", systemImage: "music.note.list")
                        .foregroundStyle(Ink.ember)
                }
            } header: {
                Overline("Other apps")
            }
            .listRowBackground(Ink.card)
        }
        .inkList()
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Ink.bg, for: .navigationBar)
        .task { await player.prefetch(playlist) }
    }

    private func open(_ query: String) {
        if let url = store.musicService.searchURL(query) {
            openURL(url)
        }
    }
}
