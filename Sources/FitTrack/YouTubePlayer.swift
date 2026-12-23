import SwiftUI
import WebKit

/// Owns one WKWebView running YouTube's official IFrame player.
/// The same web view is reused everywhere it is shown, so playback never restarts
/// when the player moves between its small and full-screen layouts.
@MainActor
final class YouTubeController: NSObject, WKScriptMessageHandler {
    enum Event {
        case ready
        case state(Int)          // -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued
        case time(Double, Double) // elapsed, duration
        case error(Int)          // 2 bad id, 5 html5 error, 100 removed, 101/150 embedding not allowed
    }

    var onEvent: ((Event) -> Void)?

    private(set) lazy var webView: WKWebView = makeWebView()
    private var pageLoaded = false
    private var playerReady = false
    private var pendingID: String?

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(WeakScriptHandler(self), name: "yt")
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: config)
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.backgroundColor = .black
        return view
    }

    func load(videoID: String) {
        if !pageLoaded {
            pageLoaded = true
            pendingID = nil
            // YouTube asks embedded players to identify the app through the page's origin/referrer.
            webView.loadHTMLString(Self.html(videoID: videoID, origin: Self.origin), baseURL: URL(string: Self.origin))
        } else if playerReady {
            webView.evaluateJavaScript("loadVideo('\(videoID)')")
        } else {
            pendingID = videoID
        }
    }

    func play() { run("playVideo()") }
    func pause() { run("pauseVideo()") }
    func stop() { run("stopVideo()") }
    func seek(to seconds: Double) { run("seekTo(\(seconds))") }

    private func run(_ js: String) {
        guard playerReady else { return }
        webView.evaluateJavaScript(js)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let name = body["event"] as? String else { return }
        switch name {
        case "ready":
            playerReady = true
            if let id = pendingID {
                pendingID = nil
                webView.evaluateJavaScript("loadVideo('\(id)')")
            }
            onEvent?(.ready)
        case "state":
            onEvent?(.state((body["data"] as? NSNumber)?.intValue ?? -1))
        case "time":
            let t = (body["t"] as? NSNumber)?.doubleValue ?? 0
            let d = (body["d"] as? NSNumber)?.doubleValue ?? 0
            onEvent?(.time(t, d))
        case "error":
            onEvent?(.error((body["data"] as? NSNumber)?.intValue ?? 0))
        default:
            break
        }
    }

    private static var origin: String {
        "https://" + (Bundle.main.bundleIdentifier ?? "fittrack.app").lowercased()
    }

    private static func html(videoID: String, origin: String) -> String {
        """
        <!DOCTYPE html>
        <html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
          html, body { margin: 0; padding: 0; background: #000; height: 100%; overflow: hidden; }
          #player { position: absolute; inset: 0; width: 100%; height: 100%; }
        </style>
        </head><body>
        <div id="player"></div>
        <script>
          function send(m) { window.webkit.messageHandlers.yt.postMessage(m); }
          var tag = document.createElement('script');
          tag.src = 'https://www.youtube.com/iframe_api';
          document.head.appendChild(tag);
          var player;
          function onYouTubeIframeAPIReady() {
            player = new YT.Player('player', {
              width: '100%', height: '100%', videoId: '\(videoID)',
              playerVars: { playsinline: 1, autoplay: 1, controls: 1, rel: 0, fs: 0, origin: '\(origin)' },
              events: {
                onReady: function (e) { e.target.playVideo(); send({ event: 'ready' }); },
                onStateChange: function (e) { send({ event: 'state', data: e.data }); },
                onError: function (e) { send({ event: 'error', data: e.data }); }
              }
            });
            setInterval(function () {
              if (player && player.getCurrentTime) {
                send({ event: 'time', t: player.getCurrentTime() || 0, d: player.getDuration() || 0 });
              }
            }, 500);
          }
          function loadVideo(id) { if (player) { player.loadVideoById(id); } }
          function playVideo() { if (player) { player.playVideo(); } }
          function pauseVideo() { if (player) { player.pauseVideo(); } }
          function stopVideo() { if (player) { player.stopVideo(); } }
          function seekTo(s) { if (player) { player.seekTo(s, true); } }
        </script>
        </body></html>
        """
    }
}

/// Avoids a retain cycle between the web view's content controller and the controller.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: YouTubeController?
    init(_ target: YouTubeController) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            target?.userContentController(controller, didReceive: message)
        }
    }
}

/// The YouTube player: a small bar above the tab bar, or full screen when expanded.
/// The video stays visible in both layouts, as YouTube requires for embedded players.
struct YouTubeDock: View {
    static let miniHeight: CGFloat = 76
    @EnvironmentObject var player: MusicPlayer

    var body: some View {
        if player.mode == .youtube, let track = player.current {
            // Swapped without animation so only one copy of the video view exists at a time.
            if player.videoExpanded {
                expanded(track)
            } else {
                mini(track)
            }
        }
    }

    private func mini(_ track: Track) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                YouTubeVideoView(controller: player.youtube)
                    .frame(width: 112, height: 63)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { player.videoExpanded = true }

                if player.isLoading {
                    ProgressView().frame(width: 34)
                } else {
                    Button { player.togglePlay() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                            .frame(width: 34, height: 34)
                    }
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.title3)
                        .frame(width: 30, height: 34)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)

            ProgressView(value: player.progressFraction)
                .tint(.red)
        }
        .frame(height: Self.miniHeight)
        .foregroundStyle(Ink.text)
        .background(Ink.raised)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.hairlineBright, lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)   // the custom tab bar is below, outside this overlay
    }

    private func expanded(_ track: Track) -> some View {
        VStack(spacing: 20) {
            HStack {
                Button { player.videoExpanded = false } label: {
                    Image(systemName: "chevron.down").font(.title3.bold())
                }
                Spacer()
                VStack(spacing: 2) {
                    Text("Playing from YouTube")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(player.playlist?.name ?? "")
                        .font(.subheadline.bold())
                }
                Spacer()
                Button { player.close() } label: {
                    Image(systemName: "xmark").font(.title3.bold())
                }
            }
            .foregroundStyle(.primary)
            .padding(.top, 8)

            YouTubeVideoView(controller: player.youtube)
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)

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
                    .tint(.red)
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
                        .font(.system(size: 72))
                        .foregroundStyle(.red)
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.title)
                }
            }
            .foregroundStyle(.primary)

            if let p = player.playlist {
                upNext(p)
            }

            Text(player.modeNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let message = player.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Ink.bg.ignoresSafeArea())
    }

    private func upNext(_ p: Playlist) -> some View {
        let upcoming = Array(p.tracks.enumerated()).filter { $0.offset > player.index }.prefix(3)
        return VStack(alignment: .leading, spacing: 8) {
            if !upcoming.isEmpty {
                Text("Up next")
                    .font(.headline)
                ForEach(Array(upcoming), id: \.element.id) { item in
                    Button {
                        player.play(p, at: item.offset)
                    } label: {
                        HStack {
                            Text(item.element.title).foregroundStyle(.primary)
                            Text(item.element.artist).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .font(.subheadline)
                        .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shows the shared YouTube web view.
struct YouTubeVideoView: UIViewRepresentable {
    let controller: YouTubeController

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        attach(to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        // The newest view takes the video in makeUIView; don't steal it back on updates.
    }

    private func attach(to container: UIView) {
        let web = controller.webView
        web.removeFromSuperview()
        web.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            web.topAnchor.constraint(equalTo: container.topAnchor),
            web.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}
