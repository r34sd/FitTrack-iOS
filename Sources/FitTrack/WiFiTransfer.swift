import Foundation
import Network
import SwiftUI

/// A tiny web server for sending songs from a computer on the same Wi-Fi.
/// It only runs while the transfer screen is open, and its address contains a random
/// code so other people on the network can't upload without seeing the screen.
@MainActor
final class WiFiTransferServer: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var address: String?
    @Published private(set) var received: [String] = []
    @Published var problem: String?

    var onFileSaved: (() -> Void)?

    private let port: NWEndpoint.Port = 8080
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let token = String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
    private static let maxUpload = 500 * 1024 * 1024  // 500 MB per file

    func start() {
        guard listener == nil else { return }
        problem = nil
        guard let ip = Self.wifiAddress() else {
            problem = "Connect your iPhone to Wi-Fi first."
            return
        }
        do {
            let l = try NWListener(using: .tcp, on: port)
            l.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.accept(conn) }
            }
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready: self.isRunning = true
                    case .failed(let error):
                        self.problem = "Couldn't start the transfer: \(error.localizedDescription)"
                        self.stop()
                    default: break
                    }
                }
            }
            l.start(queue: .main)
            listener = l
            address = "http://\(ip):\(port.rawValue)/\(token)"
        } catch {
            problem = "Couldn't start the transfer: \(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        isRunning = false
    }

    // MARK: HTTP handling

    /// Only touched on the main queue (the connection's queue and the main actor).
    private final class RequestBuffer: @unchecked Sendable {
        var data = Data()
    }

    private func accept(_ conn: NWConnection) {
        let id = ObjectIdentifier(conn)
        connections[id] = conn
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                Task { @MainActor in self?.connections[id] = nil }
            default: break
            }
        }
        conn.start(queue: .main)
        receive(conn, buffer: RequestBuffer())
    }

    private func receive(_ conn: NWConnection, buffer: RequestBuffer) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                if let data { buffer.data.append(data) }
                switch self.tryHandle(conn, buffer.data) {
                case .done: return
                case .needMore:
                    if error != nil || isComplete { conn.cancel(); return }
                    self.receive(conn, buffer: buffer)
                }
            }
        }
    }

    private enum Progress { case needMore, done }

    private func tryHandle(_ conn: NWConnection, _ data: Data) -> Progress {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > 64 * 1024 { respond(conn, status: "400 Bad Request", body: "Bad request") ; return .done }
            return .needMore
        }
        let headerText = String(decoding: data[..<headerEnd.lowerBound], as: UTF8.self)
        let lines = headerText.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2 else { respond(conn, status: "400 Bad Request", body: "Bad request"); return .done }
        let method = String(parts[0])
        let target = String(parts[1])

        var contentLength = 0
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0].lowercased() == "content-length" { contentLength = Int(pair[1]) ?? 0 }
        }
        if contentLength > Self.maxUpload {
            respond(conn, status: "413 Payload Too Large", body: "File too large")
            return .done
        }
        let bodyStart = headerEnd.upperBound
        guard data.count - bodyStart >= contentLength else { return .needMore }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))

        let comps = URLComponents(string: target)
        let path = comps?.path ?? target
        if method == "GET" && (path == "/\(token)" || path == "/\(token)/") {
            respond(conn, status: "200 OK", type: "text/html; charset=utf-8", body: Self.page(token: token))
        } else if method == "POST" && path == "/\(token)/upload" {
            let name = comps?.queryItems?.first(where: { $0.name == "name" })?.value ?? "song.mp3"
            respond(conn, status: save(body, named: name) ? "200 OK" : "415 Unsupported Media Type",
                    type: "application/json", body: "{}")
        } else {
            respond(conn, status: "404 Not Found", body: "Not found. Use the address shown in FitTrack.")
        }
        return .done
    }

    private func save(_ body: Data, named name: String) -> Bool {
        let dest = MusicLibrary.uniqueDestination(for: name)
        guard MusicLibrary.isAudio(dest), !body.isEmpty else { return false }
        do {
            try body.write(to: dest, options: .atomic)
            received.insert(dest.lastPathComponent, at: 0)
            onFileSaved?()
            return true
        } catch {
            return false
        }
    }

    private func respond(_ conn: NWConnection, status: String, type: String = "text/plain; charset=utf-8", body: String) {
        let bodyData = Data(body.utf8)
        var head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(bodyData.count)\r\n"
        head += "Connection: close\r\nCache-Control: no-store\r\n\r\n"
        conn.send(content: Data(head.utf8) + bodyData, completion: .contentProcessed { _ in conn.cancel() })
    }

    // MARK: Helpers

    static func wifiAddress() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var result: String?
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            guard let addr = iface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: iface.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result = String(cString: host)
            }
        }
        return result
    }

    private static func page(token: String) -> String {
        """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>FitTrack · Wi-Fi Transfer</title>
        <style>
          :root { color-scheme: light dark; }
          body { font-family: -apple-system, Segoe UI, Roboto, sans-serif; max-width: 640px; margin: 40px auto; padding: 0 20px; }
          h1 { font-size: 26px; margin-bottom: 4px; }
          p.sub { color: #888; margin-top: 0; }
          #drop { border: 2px dashed #f28c28; border-radius: 16px; padding: 48px 20px; text-align: center; cursor: pointer;
                  transition: background .15s; }
          #drop.over { background: rgba(242,140,40,.12); }
          #drop strong { font-size: 18px; }
          ul { list-style: none; padding: 0; }
          li { padding: 10px 0; border-bottom: 1px solid rgba(128,128,128,.25); display: flex; gap: 12px; align-items: center; }
          li span.name { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
          progress { width: 140px; accent-color: #f28c28; }
          .ok { color: #2a9d4b; } .err { color: #d33; }
        </style></head>
        <body>
          <h1>🏋️ FitTrack Wi-Fi Transfer</h1>
          <p class="sub">Send songs to your iPhone. Keep the transfer screen open in FitTrack until uploads finish.</p>
          <div id="drop"><strong>Drop songs here</strong><br><br>or click to choose files<br>
            <small>MP3, M4A, AAC, WAV, AIFF, FLAC</small></div>
          <input id="pick" type="file" multiple accept=".mp3,.m4a,.aac,.wav,.aif,.aiff,.caf,.flac,.alac,.m4b,audio/*" hidden>
          <ul id="list"></ul>
        <script>
          const drop = document.getElementById('drop'), pick = document.getElementById('pick'), list = document.getElementById('list');
          const queue = []; let busy = false;
          drop.onclick = () => pick.click();
          pick.onchange = () => { add(pick.files); pick.value = ''; };
          ['dragenter','dragover'].forEach(e => drop.addEventListener(e, ev => { ev.preventDefault(); drop.classList.add('over'); }));
          ['dragleave','drop'].forEach(e => drop.addEventListener(e, ev => { ev.preventDefault(); drop.classList.remove('over'); }));
          drop.addEventListener('drop', ev => add(ev.dataTransfer.files));
          function add(files) {
            for (const f of files) {
              const li = document.createElement('li');
              li.innerHTML = '<span class="name"></span><progress max="100" value="0"></progress><span class="st">Waiting</span>';
              li.querySelector('.name').textContent = f.name;
              list.appendChild(li); queue.push({ f, li });
            }
            next();
          }
          function next() {
            if (busy || !queue.length) return;
            busy = true;
            const { f, li } = queue.shift(), bar = li.querySelector('progress'), st = li.querySelector('.st');
            const xhr = new XMLHttpRequest();
            xhr.open('POST', '/\(token)/upload?name=' + encodeURIComponent(f.name));
            xhr.upload.onprogress = e => { if (e.lengthComputable) { bar.value = e.loaded / e.total * 100; st.textContent = Math.round(bar.value) + '%'; } };
            xhr.onload = () => {
              const ok = xhr.status === 200;
              bar.value = 100; st.textContent = ok ? 'Sent ✓' : (xhr.status === 415 ? 'Not an audio file' : 'Failed');
              st.className = 'st ' + (ok ? 'ok' : 'err'); busy = false; next();
            };
            xhr.onerror = () => { st.textContent = 'Failed (is FitTrack still open?)'; st.className = 'st err'; busy = false; next(); };
            st.textContent = '0%'; xhr.send(f);
          }
        </script>
        </body></html>
        """
    }
}

struct WiFiTransferView: View {
    @EnvironmentObject var library: MusicLibrary
    @StateObject private var server = WiFiTransferServer()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        Image(systemName: server.isRunning ? "wifi" : "wifi.slash")
                            .font(.system(size: 44))
                            .foregroundStyle(server.isRunning ? Ink.ember : Ink.text2)
                            .symbolEffect(.variableColor.iterative, isActive: server.isRunning)
                        if let address = server.address, server.isRunning {
                            Text("On your computer, open this address in a web browser:")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Text(address)
                                .font(.title3.monospaced().bold())
                                .textSelection(.enabled)
                                .multilineTextAlignment(.center)
                            Text("Your computer must be on the same Wi-Fi. Keep this screen open while songs upload.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        } else if let problem = server.problem {
                            Text(problem)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                            Button("Try Again") { server.start() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            ProgressView("Starting…")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                Section("Received (\(server.received.count))") {
                    if server.received.isEmpty {
                        Text("Songs you send will appear here.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(server.received, id: \.self) { name in
                        Label(name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                }
            }
            .navigationTitle("Wi-Fi Transfer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear {
            server.onFileSaved = { Task { await library.reload() } }
            server.start()
            UIApplication.shared.isIdleTimerDisabled = true   // keep the phone awake during uploads
        }
        .onDisappear {
            server.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}
