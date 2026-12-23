import MapKit
import SwiftUI

/// Finds good places to walk, run or cycle around a point (Apple Maps search), ranks them,
/// and gets directions there.
@MainActor
final class TrackFinder: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case walking = "Walking", running = "Running", hiking = "Hiking", cycling = "Cycling"
        var id: String { rawValue }

        var activity: ActivityType {
            switch self {
            case .walking: return .walking
            case .running: return .running
            case .hiking: return .hiking
            case .cycling: return .cycling
            }
        }

        var symbol: String {
            switch self {
            case .walking: return "figure.walk"
            case .running: return "figure.run"
            case .hiking: return "figure.hiking"
            case .cycling: return "figure.outdoor.cycle"
            }
        }

        fileprivate var queries: [String] {
            switch self {
            case .walking: return ["walking trail", "park", "walkway", "promenade", "hiking trail", "corniche"]
            case .running: return ["running track", "park", "walking trail", "promenade", "corniche", "stadium"]
            case .hiking: return ["hiking trail", "mountain", "trailhead", "nature reserve", "national park", "mountain trail", "summit", "wadi"]
            case .cycling: return ["bike path", "cycling track", "bike trail", "park", "corniche", "promenade"]
            }
        }

        /// Rough travel time from a walking-time estimate.
        func time(fromWalking seconds: TimeInterval) -> TimeInterval {
            switch self {
            case .walking: return seconds
            case .running: return seconds / 2.1
            case .hiking: return seconds * 1.35   // slower on rough, climbing ground
            case .cycling: return seconds / 3.6
            }
        }

        var googleTravelMode: String { self == .cycling ? "bicycling" : "walking" }
    }

    struct Place: Identifiable, Equatable {
        let id = UUID()
        let name: String
        let category: String
        let symbol: String
        let coordinate: CLLocationCoordinate2D
        let distance: Double      // metres from the search centre
        let score: Double
        let mapItem: MKMapItem

        static func == (a: Place, b: Place) -> Bool { a.id == b.id }
    }

    @Published var mode: Mode = .walking
    @Published private(set) var places: [Place] = []
    @Published private(set) var isSearching = false
    @Published private(set) var areaName: String?
    @Published private(set) var searchCenter: CLLocationCoordinate2D?
    @Published var message: String?

    @Published var selected: Place?
    @Published private(set) var route: MKRoute?
    @Published private(set) var routeLoading = false

    // MARK: Search

    /// Finds an area by name ("Hyde Park", "Riyadh", "Brooklyn") and searches tracks there.
    func searchArea(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        isSearching = true
        message = nil
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.resultTypes = [.address, .pointOfInterest]
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let item = response.mapItems.first else {
                isSearching = false
                message = "Couldn't find \"\(q)\"."
                return
            }
            await search(around: item.placemark.coordinate, areaName: item.name ?? q)
        } catch {
            isSearching = false
            message = "Couldn't find \"\(q)\"."
        }
    }

    /// Searches several kinds of places around `center` and ranks the results.
    func search(around center: CLLocationCoordinate2D, areaName: String?) async {
        isSearching = true
        message = nil
        selected = nil
        route = nil
        self.areaName = areaName
        searchCenter = center
        let mode = self.mode
        let radius: Double = mode == .hiking ? 60_000 : 12_000
        let region = MKCoordinateRegion(center: center, latitudinalMeters: radius, longitudinalMeters: radius)
        let centerLoc = CLLocation(latitude: center.latitude, longitude: center.longitude)

        var items: [(MKMapItem, String)] = []
        await withTaskGroup(of: [(MKMapItem, String)].self) { group in
            for q in mode.queries {
                group.addTask {
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = q
                    request.region = region
                    request.resultTypes = .pointOfInterest
                    let found = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
                    return found.map { ($0, q) }
                }
            }
            for await batch in group { items.append(contentsOf: batch) }
        }

        var results: [Place] = []
        for (item, query) in items {
            let coord = item.placemark.coordinate
            let loc = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            let distance = loc.distance(from: centerLoc)
            guard distance < (mode == .hiking ? 70_000 : 15_000) else { continue }
            let name = item.name ?? "Unnamed place"
            // Skip duplicates (same name, or within 150 m of one we have).
            if results.contains(where: { $0.name.lowercased() == name.lowercased()
                || CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude).distance(from: loc) < 150 }) {
                continue
            }
            let (category, symbol, bonus) = Self.classify(item, query: query, mode: mode)
            let score = bonus - distance / 1000 * (mode == .hiking ? 0.12 : 0.55)
            results.append(Place(name: name, category: category, symbol: symbol, coordinate: coord,
                                 distance: distance, score: score, mapItem: item))
        }
        places = Array(results.sorted { $0.score > $1.score }.prefix(12))
        isSearching = false
        if places.isEmpty { message = "No tracks found here. Try another area." }
    }

    private static func classify(_ item: MKMapItem, query: String, mode: Mode) -> (String, String, Double) {
        let name = (item.name ?? "").lowercased()
        var bonus = 0.0
        let trailWords = ["trail", "track", "walk", "path", "promenade", "corniche", "greenway", "boardwalk", "waterfront", "loop"]
        let bikeWords = ["bike", "cycl", "bicycle", "velo"]
        if trailWords.contains(where: name.contains) { bonus += 3 }
        if mode == .cycling && bikeWords.contains(where: name.contains) { bonus += 3 }
        let mountainWords = ["mount", "jabal", "jebel", "peak", "summit", "hill", "ridge", "canyon", "wadi", "falls"]
        if mode == .hiking && mountainWords.contains(where: name.contains) {
            return ("Mountain", "mountain.2.fill", bonus + 4)
        }

        switch item.pointOfInterestCategory {
        case .park?:
            bonus += 2.5
            return ("Park", "tree.fill", bonus)
        case .nationalPark?:
            bonus += 3
            return ("National park", "mountain.2.fill", bonus)
        case .beach?:
            bonus += 2
            return ("Beach", "beach.umbrella.fill", bonus)
        case .stadium?:
            bonus += mode == .running ? 1.5 : 0
            return ("Stadium", "sportscourt.fill", bonus)
        case .fitnessCenter?:
            return ("Gym", "dumbbell.fill", bonus - 2)
        default:
            if bikeWords.contains(where: name.contains) || query.contains("bike") || query.contains("cycl") {
                return ("Cycling track", "bicycle", bonus + 1)
            }
            if query.contains("trail") { return ("Trail", "figure.hiking", bonus + 1) }
            if query == "corniche" || query == "promenade" || query == "walkway" {
                return ("Promenade", "figure.walk", bonus + 1)
            }
            return (query.capitalized, "mappin", bonus)
        }
    }

    // MARK: Directions

    func select(_ place: Place?, from origin: CLLocationCoordinate2D?) async {
        selected = place
        route = nil
        guard let place else { return }
        routeLoading = true
        let request = MKDirections.Request()
        if let origin {
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        } else {
            request.source = MKMapItem.forCurrentLocation()
        }
        request.destination = place.mapItem
        request.transportType = .walking   // MapKit's on-foot routing also suits bikes on paths
        let response = try? await MKDirections(request: request).calculate()
        if selected == place {
            route = response?.routes.first
            routeLoading = false
        }
    }

    func openInGoogleMaps(_ place: Place) -> URL? {
        let c = place.coordinate
        return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(c.latitude),\(c.longitude)&travelmode=\(mode.googleTravelMode)")
    }

    func openInAppleMaps(_ place: Place) {
        place.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}
