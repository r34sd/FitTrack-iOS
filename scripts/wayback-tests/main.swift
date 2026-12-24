import Foundation

// Checks for Sources/FitTrack/WayBack.swift. Run with scripts/test-wayback.sh.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok    \(what)" : "FAIL  \(what)")
    if !ok { failures += 1 }
}
func near(_ a: Double, _ b: Double, _ by: Double) -> Bool { abs(a - b) <= by }

/// Metres east and north of a point in London.
func p(_ x: Double, _ y: Double) -> RoutePoint {
    RoutePoint(lat: 51.5 + y / 111_195, lon: -0.16 + x / (111_195 * cos(51.5 * .pi / 180)))
}
func line(_ corners: (Double, Double)...) -> [RoutePoint] {
    var out = [p(corners[0].0, corners[0].1)]
    for (a, b) in zip(corners, corners.dropFirst()) {
        let n = Int(max(abs(b.0 - a.0), abs(b.1 - a.1)) / 10)
        for i in 1...n { out.append(p(a.0 + (b.0 - a.0) * Double(i) / Double(n), a.1 + (b.1 - a.1) * Double(i) / Double(n))) }
    }
    return out
}

do {
    var g = PathGuide.wayBack(line((0, 0), (500, 0), (500, 300)))!
    check(g.points.last == p(0, 0) && g.back, "the way back ends at the start")
    let far = g.update(p(500, 300))
    check(near(far.remaining, 800, 10) && compassPoint(far.direction) == "south", "leads back along the same path")
    let turned = g.update(p(300, 0))
    check(near(turned.remaining, 300, 10) && compassPoint(turned.direction) == "west" && !turned.arrived, "follows the corner")
    check(near(metresBetween(g.ahead[0], p(300, 0)), 0, 1), "draws only what's left")
    check(g.update(p(5, 0)).arrived, "knows when you're back")
}
do {
    var g = PathGuide.wayBack(line((0, 0), (500, 0)))!
    g.update(p(300, 0))
    let off = g.update(p(300, 80))
    check(off.offPath && near(off.offBy, 80, 2) && compassPoint(off.direction) == "south", "points back to the line when off it")
    check(g.update(p(300, 30)).offPath, "stays off until properly back")
    check(!g.update(p(290, 5)).offPath, "notices rejoining the line")
}
do {
    let g = PathGuide.wayBack(line((0, 0), (300, 0), (300, 200), (300, 0), (400, 0)))!
    check(near(g.length, 400, 25), "skips dead ends")
}
do {
    var g = PathGuide(line((0, 0), (200, 0), (200, 200), (0, 200), (0, 0)))!
    let p0 = g.update(p(0, 0))
    check(!p0.arrived && near(p0.remaining, 800, 20), "a loop starts at its beginning")
}
do {
    // Out and back over the same ground, without skipping: progress mustn't jump to the return leg.
    var g = PathGuide(line((0, 0), (400, 0), (0, 0)))!
    for x in stride(from: 0.0, through: 200, by: 10) { g.update(p(x, 0)) }
    check(near(g.progress!.remaining, 600, 10), "paths that double back don't make progress jump")
}
check(PathGuide.wayBack([p(0, 0)]) == nil && PathGuide([p(0, 0), p(0, 0)]) == nil && PathGuide([]) == nil, "needs a line")
do {
    let long = (0..<20_000).map { p(Double($0) * 9, 0) }
    let kept = thinnedIndices(long)
    check(kept.first == 0 && kept.last == 19_999 && kept.count == 3000, "long tracks keep both ends")
    check(thinnedIndices([p(0, 0), p(3, 0)]) == [0, 1] && thinnedIndices([]) == [], "short tracks too")
    let began = Date()
    _ = PathGuide.wayBack(long)
    check(Date().timeIntervalSince(began) < 3, "long walks are quick to turn around")
}
do {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("fittrack-\(UUID().uuidString)/new")
    defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
    let saver = TrackSaver(folder: folder)
    check(saver.read() == nil, "nothing to recover at first")
    var t = SavedTrack(type: "walking", start: Date(), savedAt: Date(), pausedAt: nil, pausedTotal: 5, autoPaused: false,
                       points: line((0, 0), (100, 0)), altitudes: [1, 2], maxAltitude: nil, distance: 90, elevationGain: 0,
                       steps: 120, autoStarted: false, guide: nil, back: false)
    saver.save(t)
    t.distance = 100
    saver.save(t)
    let back = TrackSaver(folder: folder).read()
    check(back == nil || back?.distance == 90 || back?.distance == 100, "file is always readable")
    let r = saver.read()
    check(r?.distance == 100 && r?.points == t.points && r?.start == t.start, "a cut-off walk is recovered in full")
    saver.clear()
    check(saver.read() == nil, "a finished walk isn't recovered")
}
print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
