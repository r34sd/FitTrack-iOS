import Foundation

// Only Foundation here, so scripts/test-wayback.sh can test this file without an iPhone.

struct RoutePoint: Codable, Hashable {
    var lat: Double
    var lon: Double
}

private let metresPerDegree = 6_371_000 * Double.pi / 180

/// Great-circle distance in metres.
func metresBetween(_ a: RoutePoint, _ b: RoutePoint) -> Double {
    let la = a.lat * .pi / 180, lb = b.lat * .pi / 180
    let dLat = lb - la, dLon = (b.lon - a.lon) * .pi / 180
    let h = pow(sin(dLat / 2), 2) + cos(la) * cos(lb) * pow(sin(dLon / 2), 2)
    return 2 * 6_371_000 * asin(min(1, sqrt(h)))
}

/// Compass direction from `a` to `b` in degrees (0 = north, 90 = east).
func bearing(_ a: RoutePoint, _ b: RoutePoint) -> Double {
    let la = a.lat * .pi / 180, lb = b.lat * .pi / 180, d = (b.lon - a.lon) * .pi / 180
    let degrees = atan2(sin(d) * cos(lb), cos(la) * sin(lb) - sin(la) * cos(lb) * cos(d)) * 180 / .pi
    return (degrees + 360).truncatingRemainder(dividingBy: 360)
}

func compassPoint(_ degrees: Double) -> String {
    ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][Int((degrees + 22.5) / 45) % 8]
}

/// Which points of a track to keep: at least ~8 m apart, at most `limit`, always with the first and last one.
func thinnedIndices(_ points: [RoutePoint], limit: Int = 3000) -> [Int] {
    var keep: [Int] = []
    for i in points.indices where keep.isEmpty || metresBetween(points[keep[keep.count - 1]], points[i]) >= 8 { keep.append(i) }
    if let last = keep.last, last != points.count - 1 { keep.append(points.count - 1) }
    guard keep.count > limit else { return keep }
    return (0..<limit).map { keep[$0 * (keep.count - 1) / (limit - 1)] }
}

/// Guides someone along a line of points, using only GPS: no map or internet needed.
struct PathGuide {
    struct Progress: Equatable {
        /// Metres left along the line.
        var remaining: Double
        /// Metres away from the line.
        var offBy: Double
        /// Which way to head, in degrees from north.
        var direction: Double
        var offPath: Bool
        var arrived: Bool
    }

    private struct Hit {
        let segment: Int
        let along: Double
        let off: Double
        let point: RoutePoint
    }

    let points: [RoutePoint]
    /// The line leads back to where the session started.
    let back: Bool
    private(set) var progress: Progress?
    /// Metres from the beginning to each point.
    private let reach: [Double]
    private var last: Hit?

    var length: Double { reach[reach.count - 1] }

    /// Nil if there's no line to follow.
    init?(_ points: [RoutePoint], back: Bool = false) {
        guard let first = points.first, points.contains(where: { $0 != first }) else { return nil }
        self.points = points
        self.back = back
        var reach = [0.0]
        for i in 1..<points.count { reach.append(reach[i - 1] + metresBetween(points[i - 1], points[i])) }
        self.reach = reach
    }

    /// The way back along a walked track. Detours are left out: where the track passes within 10 m of itself,
    /// it goes straight on, so walking up a dead end and back isn't repeated.
    static func wayBack(_ walked: [RoutePoint]) -> PathGuide? {
        guard walked.count > 1 else { return nil }
        let line = Array(thinnedIndices(walked, limit: 4000).map { walked[$0] }.reversed())
        struct Cell: Hashable { let x: Int, y: Int }
        // Metres on a flat grid of 10 m cells, so finding nearby points stays quick on long walks.
        let kx = metresPerDegree * cos(line[0].lat * .pi / 180)
        let xy = line.map { (x: ($0.lon - line[0].lon) * kx, y: ($0.lat - line[0].lat) * metresPerDegree) }
        func cell(_ i: Int) -> Cell { Cell(x: Int((xy[i].x / 10).rounded(.down)), y: Int((xy[i].y / 10).rounded(.down))) }
        var cells: [Cell: [Int]] = [:]
        for i in line.indices { cells[cell(i), default: []].append(i) }

        var out: [RoutePoint] = []
        var i = 0
        while i < line.count {
            out.append(line[i])
            var next = i + 1
            let c = cell(i)
            for x in c.x - 1...c.x + 1 {
                for y in c.y - 1...c.y + 1 {
                    for j in cells[Cell(x: x, y: y)] ?? [] where j > next && hypot(xy[j].x - xy[i].x, xy[j].y - xy[i].y) < 10 { next = j }
                }
            }
            i = next
        }
        return PathGuide(out, back: true)
    }

    @discardableResult
    mutating func update(_ here: RoutePoint) -> Progress {
        let hit = locate(here)
        last = hit
        let remaining = length - hit.along
        // Different limits for leaving and rejoining, so GPS noise doesn't flip it back and forth.
        let offPath = hit.off > (progress?.offPath == true ? 20 : 40)
        // On the line: aim a little ahead. Off it: aim for the nearest part of it.
        let target = hit.off > 25 ? hit.point : point(at: hit.along + 25)
        let arrived = progress?.arrived == true || (remaining < 20 && hit.off < 25)
        let now = Progress(remaining: remaining, offBy: hit.off, direction: bearing(here, target), offPath: offPath, arrived: arrived)
        progress = now
        return now
    }

    /// What's left of the line, for drawing.
    var ahead: [RoutePoint] {
        guard let last else { return points }
        return [last.point] + points[(last.segment + 1)...]
    }

    private func locate(_ here: RoutePoint) -> Hit {
        let all = (0..<points.count - 1).map { project(here, $0) }
        let nearest = all.min { $0.off < $1.off }!
        guard let last else {
            // A loop begins and ends in the same place: take the earliest part that fits.
            return all.first { $0.off <= nearest.off + 15 }!
        }
        // Stay near the last position, so paths that cross or double back don't make progress jump.
        let window = last.along - 60...last.along + 300
        guard let nearby = all.filter({ window.contains($0.along) }).min(by: { $0.off < $1.off }) else { return nearest }
        return nearest.off < nearby.off - 20 ? nearest : nearby
    }

    /// The closest point to `here` on segment `i`.
    private func project(_ here: RoutePoint, _ i: Int) -> Hit {
        let a = points[i], b = points[i + 1]
        let kx = metresPerDegree * cos(here.lat * .pi / 180)
        let ax = (a.lon - here.lon) * kx, ay = (a.lat - here.lat) * metresPerDegree
        let dx = (b.lon - a.lon) * kx, dy = (b.lat - a.lat) * metresPerDegree
        let lengthSq = dx * dx + dy * dy
        let t = lengthSq == 0 ? 0 : min(1, max(0, -(ax * dx + ay * dy) / lengthSq))
        return Hit(segment: i, along: reach[i] + t * (reach[i + 1] - reach[i]), off: hypot(ax + t * dx, ay + t * dy),
                   point: RoutePoint(lat: a.lat + t * (b.lat - a.lat), lon: a.lon + t * (b.lon - a.lon)))
    }

    private func point(at metres: Double) -> RoutePoint {
        guard let i = reach.firstIndex(where: { $0 >= metres }) else { return points[points.count - 1] }
        guard i > 0 else { return points[0] }
        let t = (metres - reach[i - 1]) / (reach[i] - reach[i - 1])
        let a = points[i - 1], b = points[i]
        return RoutePoint(lat: a.lat + t * (b.lat - a.lat), lon: a.lon + t * (b.lon - a.lon))
    }
}

/// The walk being recorded, as kept on disk in case the app is closed or the battery dies.
struct SavedTrack: Codable {
    var type: String
    var start: Date
    var savedAt: Date
    var pausedAt: Date?
    var pausedTotal: TimeInterval
    var autoPaused: Bool
    var points: [RoutePoint]
    var altitudes: [Double]
    var maxAltitude: Double?
    var distance: Double
    var elevationGain: Double
    var steps: Int
    var autoStarted: Bool
    var guide: [RoutePoint]?
    var back: Bool
}

/// Reads and writes the current walk, in order, off the main thread.
final class TrackSaver: @unchecked Sendable {
    private let queue = DispatchQueue(label: "FitTrack.track")
    private let file: URL

    init(folder: URL? = nil) {
        let folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        file = folder.appendingPathComponent("track.json")
    }

    func save(_ track: SavedTrack) {
        queue.async { [file] in
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(track).write(to: file, options: .atomic)
            } catch {
                print("Couldn't save the current track: \(error)")
            }
        }
    }

    func clear() {
        queue.async { [file] in try? FileManager.default.removeItem(at: file) }
    }

    func read() -> SavedTrack? {
        queue.sync { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(SavedTrack.self, from: $0) } }
    }
}
