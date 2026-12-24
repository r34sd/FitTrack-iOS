import AVFoundation
import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

/// One of the user's own songs: a file added to FitTrack (Files import, Wi-Fi transfer or USB),
/// or a song downloaded in the Music app, which FitTrack only reads (`libraryItem` is set).
struct LocalSong: Identifiable {
    let url: URL
    var title: String
    var artist: String
    var duration: Double
    var artwork: UIImage?
    var libraryItem: MPMediaItem?
    var id: String { url.absoluteString }
    /// Cover art. For Music app songs it's only loaded when shown, as there can be thousands.
    var cover: UIImage? { artwork ?? libraryItem?.artwork?.image(at: CGSize(width: 300, height: 300)) }
}

/// The user's own songs: files in the app's Documents/Music folder, and songs downloaded in the Music app.
@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var songs: [LocalSong] = []
    @Published private(set) var isScanning = false
    /// Whether FitTrack may read the Music app's songs.
    @Published private(set) var access = MPMediaLibrary.authorizationStatus()
    /// Downloaded songs that are copy-protected (Apple Music subscription), so only the Music app can play them.
    @Published private(set) var protectedCount = 0

    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac", "alac", "m4b"]

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var folder: URL {
        let url = documents.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func isAudio(_ url: URL) -> Bool {
        audioExtensions.contains(url.pathExtension.lowercased())
    }

    /// A file name inside the Music folder that doesn't overwrite an existing song.
    static func uniqueDestination(for name: String) -> URL {
        let clean = sanitize(name)
        let base = (clean as NSString).deletingPathExtension
        let ext = (clean as NSString).pathExtension
        var url = folder.appendingPathComponent(clean)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    static func sanitize(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters)
        let cleaned = last.components(separatedBy: bad).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty || cleaned.hasPrefix(".") ? "song-\(UUID().uuidString.prefix(6)).mp3" : cleaned
    }

    /// Re-reads the Music folder. Songs copied over USB land in Documents, so they're moved into Music first.
    func reload() async {
        isScanning = true
        defer { isScanning = false }
        let fm = FileManager.default
        if let rootFiles = try? fm.contentsOfDirectory(at: Self.documents, includingPropertiesForKeys: nil) {
            for file in rootFiles where Self.isAudio(file) {
                try? fm.moveItem(at: file, to: Self.uniqueDestination(for: file.lastPathComponent))
            }
        }
        let files = ((try? fm.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter(Self.isAudio)

        var loaded: [LocalSong] = []
        let known = songs.filter { $0.libraryItem == nil }
        for file in files {
            if let existing = known.first(where: { $0.url == file }) {
                loaded.append(existing)
            } else {
                loaded.append(await Self.readSong(file))
            }
        }
        access = MPMediaLibrary.authorizationStatus()
        let library = access == .authorized ? await Self.musicAppSongs() : (songs: [], protected: 0)
        protectedCount = library.protected
        // A song that was also added to FitTrack is listed once.
        func key(_ s: LocalSong) -> String { "\(s.title.lowercased())|\(s.artist.lowercased())|\(Int(s.duration.rounded()))" }
        var seen = Set(loaded.map(key))
        loaded += library.songs.filter { seen.insert(key($0)).inserted }
        songs = loaded.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// Asks to read the Music app's songs (iOS shows the question once), then lists them.
    func requestAccess() async {
        _ = await MPMediaLibrary.requestAuthorization()
        await reload()
    }

    /// Songs downloaded to this iPhone in the Music app, and how many are copy-protected.
    nonisolated private static func musicAppSongs() async -> (songs: [LocalSong], protected: Int) {
        let query = MPMediaQuery.songs()
        query.addFilterPredicate(MPMediaPropertyPredicate(value: false, forProperty: MPMediaItemPropertyIsCloudItem))
        var found: [LocalSong] = []
        var protected = 0
        for item in query.items ?? [] {
            guard let url = item.assetURL, !item.hasProtectedAsset else {
                protected += 1
                continue
            }
            found.append(LocalSong(url: url,
                                   title: item.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
                                   artist: item.artist.flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown artist",
                                   duration: item.playbackDuration,
                                   libraryItem: item))
        }
        return (found, protected)
    }

    nonisolated static func readSong(_ url: URL) async -> LocalSong {
        let asset = AVURLAsset(url: url)
        let meta = (try? await asset.load(.commonMetadata)) ?? []
        func string(_ id: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: meta, filteredByIdentifier: id).first else { return nil }
            return try? await item.load(.stringValue)
        }
        let title = await string(.commonIdentifierTitle)
        let artist = await string(.commonIdentifierArtist)
        var artwork: UIImage?
        if let item = AVMetadataItem.metadataItems(from: meta, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await item.load(.dataValue) {
            artwork = UIImage(data: data)
        }
        let seconds = (try? await asset.load(.duration))?.seconds ?? 0
        let fallback = url.deletingPathExtension().lastPathComponent
        return LocalSong(url: url,
                         title: (title?.isEmpty == false ? title : nil) ?? fallback,
                         artist: (artist?.isEmpty == false ? artist : nil) ?? "Unknown artist",
                         duration: seconds.isFinite ? seconds : 0,
                         artwork: artwork)
    }

    /// A song just received from another app's Share menu, waiting for "Play now?".
    @Published var sharedSong: LocalSong?
    @Published var shareProblem: String?

    /// Copies files (Files picker or Share menu) into the library. Returns the new files' locations.
    @discardableResult
    func importFiles(_ urls: [URL]) async -> [URL] {
        var added: [URL] = []
        let fm = FileManager.default
        for url in urls where Self.isAudio(url) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let dest = Self.uniqueDestination(for: url.lastPathComponent)
            if (try? fm.copyItem(at: url, to: dest)) != nil {
                added.append(dest)
                // iOS may hand shared files over through Documents/Inbox; don't keep a second copy.
                if url.path.hasPrefix(Self.documents.appendingPathComponent("Inbox").path) {
                    try? fm.removeItem(at: url)
                }
            }
        }
        await reload()
        return added
    }

    /// Called when FitTrack is chosen in another app's Share menu.
    func receiveShared(_ url: URL) async {
        guard Self.isAudio(url) else {
            shareProblem = "FitTrack can only add song files (MP3, M4A, WAV, AIFF, FLAC)."
            return
        }
        guard let dest = await importFiles([url]).first else {
            shareProblem = "Couldn't add \"\(url.lastPathComponent)\". Please try again."
            return
        }
        sharedSong = songs.first { $0.url == dest }
    }

    /// Deletes FitTrack's copy. Songs in the Music app are never touched.
    func delete(_ song: LocalSong) {
        guard song.libraryItem == nil else { return }
        try? FileManager.default.removeItem(at: song.url)
        songs.removeAll { $0.url == song.url }
        Task { await reload() }   // the Music app may have the same song
    }
}

// MARK: - Views

/// Entry card on the Music tab.
struct MyMusicCard: View {
    @EnvironmentObject var library: MusicLibrary

    var body: some View {
        NavigationLink {
            LocalLibraryView()
        } label: {
            PremiumCard(glow: Ink.aqua, padding: 14, radius: 24) {
                HStack(spacing: 14) {
                    Image(systemName: "music.note.house.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(LinearGradient(colors: Brand.aqua, startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("My Music")
                            .font(.titleMedium)
                            .foregroundStyle(Ink.text)
                        Text(library.songs.isEmpty
                             ? "The songs on this iPhone. They play with the screen locked."
                             : "\(library.songs.count) song\(library.songs.count == 1 ? "" : "s") · plays with the screen locked")
                            .font(.bodySmall)
                            .foregroundStyle(Ink.text2)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Ink.text3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

struct LocalLibraryView: View {
    @EnvironmentObject var library: MusicLibrary
    @EnvironmentObject var player: MusicPlayer
    @Environment(\.openURL) private var openURL
    @State private var showImporter = false
    @State private var showTransfer = false
    @State private var toast: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    GradientButton(title: "Play", symbol: "play.fill", colors: Brand.aqua,
                                   enabled: !library.songs.isEmpty) {
                        player.playLocal(library.songs)
                    }
                    OutlineButton(title: "Shuffle", symbol: "shuffle") {
                        player.playLocal(library.songs, shuffled: true)
                    }
                    .disabled(library.songs.isEmpty)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if library.access != .authorized {
                Section {
                    Button {
                        if library.access == .notDetermined {
                            Task { await library.requestAccess() }
                        } else if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    } label: {
                        Label("Show songs from the Music app", systemImage: "music.note.list")
                    }
                } footer: {
                    Text(library.access == .notDetermined
                         ? "Allow access, and the songs downloaded in your Music app appear here."
                         : "To see the songs downloaded in your Music app, turn on Media & Apple Music for FitTrack in Settings.")
                }
                .listRowBackground(Ink.card)
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Import from Files", systemImage: "folder.fill")
                }
                Button {
                    showTransfer = true
                } label: {
                    Label("Wi-Fi Transfer from computer", systemImage: "wifi")
                }
                DisclosureGroup {
                    Text("In Safari, Files, Mail, WhatsApp or any app, tap the Share button on a song file and choose FitTrack. If you don't see it, tap More and turn FitTrack on.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Share from another app", systemImage: "square.and.arrow.up")
                }
                DisclosureGroup {
                    Text("Connect your iPhone to your computer with a cable. On Windows, open the Apple Devices app (or iTunes), select your iPhone, go to Files → FitTrack and drag songs in. You can also use the Files app on your iPhone: On My iPhone → FitTrack.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Copy over USB cable", systemImage: "cable.connector")
                }
            } header: {
                Overline("Add songs")
            }
            .listRowBackground(Ink.card)

            Section {
                if library.songs.isEmpty {
                    Text(library.isScanning ? "Loading…" : "No songs yet. Songs downloaded in the Music app appear here, or add MP3, M4A, WAV or FLAC files using the options above.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(library.songs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        player.playLocal(library.songs, at: index)
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(url: nil, colors: [.indigo, .purple], size: 46, image: song.cover)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .foregroundStyle(player.isCurrentFile(song.url) ? Ink.aqua : Ink.text)
                                    .lineLimit(1)
                                Text("\(song.artist) · \(durationString(song.duration))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if player.isCurrentFile(song.url) && player.isPlaying {
                                Image(systemName: "speaker.wave.2.fill")
                                    .foregroundStyle(Ink.aqua)
                                    .symbolEffect(.variableColor.iterative, isActive: true)
                            }
                        }
                    }
                    .swipeActions {
                        if song.libraryItem == nil {
                            Button(role: .destructive) {
                                library.delete(song)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Overline("Songs (\(library.songs.count))")
            } footer: {
                if library.protectedCount > 0 {
                    Text("\(library.protectedCount) more downloaded from Apple Music \(library.protectedCount == 1 ? "is" : "are") copy-protected and can only be played in the Music app.")
                }
            }
            .listRowBackground(Ink.card)
        }
        .inkList()
        .navigationTitle("My Music")
        .toolbarBackground(Ink.bg, for: .navigationBar)
        .refreshable { await library.reload() }
        .task {
            if library.access == .notDetermined { await library.requestAccess() } else { await library.reload() }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                let added = await library.importFiles(urls).count
                toast = added == 0 ? "No songs were added." : "Added \(added) song\(added == 1 ? "" : "s")."
            }
        }
        .sheet(isPresented: $showTransfer, onDismiss: { Task { await library.reload() } }) {
            WiFiTransferView()
        }
        .alert(toast ?? "", isPresented: Binding(get: { toast != nil }, set: { if !$0 { toast = nil } })) {
            Button("OK") { toast = nil }
        }
    }
}
