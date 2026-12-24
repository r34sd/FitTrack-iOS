import MapKit
import SwiftUI

/// The Routes tab: live map, GPS tracking, and the best walking / running / cycling tracks nearby or anywhere.
struct RoutesView: View {
    @EnvironmentObject var store: WorkoutStore
    @EnvironmentObject var routes: RouteTracker
    @StateObject private var finder = TrackFinder()
    @StateObject private var connection = Connection()
    @Environment(\.openURL) private var openURL

    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selection: UUID?
    @State private var areaQuery = ""
    @FocusState private var searchFocused: Bool
    @State private var confirmDiscard = false

    private let tabIndex = 2

    var body: some View {
        ZStack(alignment: .top) {
            map
                .ignoresSafeArea(edges: .top)

            VStack(spacing: 10) {
                header
                if routes.session == nil { searchBar }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 18)
            .background(
                LinearGradient(colors: [Ink.bg, Ink.bg.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .top)
            )
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomPanel
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .background(Ink.bg)
        .onChange(of: store.selectedTab) { _, tab in
            if tab == tabIndex { routes.locate() } else { routes.idle() }
        }
        .onAppear { if store.selectedTab == tabIndex { routes.locate() } }
        .onChange(of: selection) { _, id in
            guard let id, let place = finder.places.first(where: { $0.id == id }) else { return }
            select(place)
        }
        .onChange(of: routes.session != nil) { _, tracking in
            if tracking { withAnimation { camera = .userLocation(followsHeading: false, fallback: .automatic) } }
        }
        .confirmationDialog("Discard this session?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { routes.discard() }
        }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera, selection: $selection) {
            UserAnnotation()

            if routes.session == nil, let route = finder.route {
                MapPolyline(route.polyline).stroke(Ink.aqua.opacity(0.9), style: guideStroke)
            }
            if let guide = routes.session?.guide, !guide.back {
                MapPolyline(coordinates: guide.ahead.map(\.coordinate)).stroke(Ink.aqua.opacity(0.9), style: guideStroke)
            }

            if let s = routes.session, s.points.count > 1 {
                MapPolyline(coordinates: s.points)
                    .stroke(LinearGradient(colors: Brand.ember, startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }

            // The way back lies on the walked line, so it's drawn over it.
            if let guide = routes.session?.guide, guide.back {
                MapPolyline(coordinates: guide.ahead.map(\.coordinate)).stroke(Ink.aqua, style: guideStroke)
            }
            if let start = routes.session?.points.first {
                Annotation("Start", coordinate: start) { RouteDot(color: .green) }
            }

            if routes.session == nil {
                ForEach(finder.places) { place in
                    Marker(place.name, systemImage: place.symbol, coordinate: place.coordinate)
                        .tint(finder.selected == place ? Ink.ember : Ink.aqua)
                        .tag(place.id)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .including([.park, .nationalPark, .beach, .stadium])))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
    }

    private var guideStroke: StrokeStyle { StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [2, 10]) }

    // MARK: Header & search

    private var header: some View {
        HStack(alignment: .center) {
            ScreenHeader(overline: routes.session == nil ? (finder.areaName.map { "Exploring · \($0)" } ?? "Explore") : "Live · GPS",
                         title: routes.session.map { $0.type.label } ?? "Routes")
            if routes.session == nil {
                RoundIconButton(symbol: "location.fill", tint: Ink.aqua) {
                    findNearMe()
                }
            }
        }
    }

    private var searchBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Ink.text3)
                TextField("", text: $areaQuery, prompt: Text("Search any area, park or city").foregroundStyle(Ink.text3))
                    .foregroundStyle(Ink.text)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit { searchArea() }
                if !areaQuery.isEmpty {
                    Button { areaQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.text3)
                    }
                }
            }
            .font(.bodyLarge)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(Ink.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Ink.hairlineBright))

            PillPicker(options: TrackFinder.Mode.allCases, selection: $finder.mode, height: 32) { $0.rawValue }
                .onChange(of: finder.mode) { _, _ in
                    if let c = finder.searchCenter {
                        Task { await finder.search(around: c, areaName: finder.areaName) }
                    }
                }
        }
    }

    // MARK: Bottom panel

    @ViewBuilder
    private var bottomPanel: some View {
        if let s = routes.session {
            livePanel(s)
        } else if routes.access == .denied {
            locationDeniedPanel
        } else if let place = finder.selected {
            placePanel(place)
        } else {
            explorePanel
        }
    }

    private var explorePanel: some View {
        PremiumCard(padding: 16, radius: 26) {
            if finder.isSearching {
                HStack(spacing: 10) {
                    ProgressView().tint(Ink.aqua)
                    Text("Finding the best \(finder.mode.rawValue.lowercased()) tracks…")
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
            } else if !finder.places.isEmpty {
                HStack {
                    Overline("Best \(finder.mode.rawValue.lowercased()) tracks", color: Ink.aqua)
                    Spacer()
                    Text("\(finder.places.count) found")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.text3)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(finder.places.enumerated()), id: \.element.id) { index, place in
                            placeChip(place, rank: index + 1)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 12)
            } else {
                Text(finder.message ?? "Find parks, trails and bike paths near you, or search any area above.")
                    .font(.bodySmall)
                    .foregroundStyle(Ink.text2)
                    .padding(.bottom, 12)
            }

            HStack(spacing: 10) {
                OutlineButton(title: "Best tracks", symbol: "sparkle.magnifyingglass") { findNearMe() }
                GradientButton(title: "Start", symbol: finder.mode.symbol) {
                    routes.start(finder.mode.activity)
                }
                .frame(width: 130)
            }
        }
    }

    private func placeChip(_ place: TrackFinder.Place, rank: Int) -> some View {
        Button {
            selection = place.id
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: place.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Ink.aqua)
                    Text("#\(rank)")
                        .font(.labelMedium.monospacedDigit())
                        .foregroundStyle(rank == 1 ? Ink.gold : Ink.text3)
                }
                Text(place.name)
                    .font(.labelLarge)
                    .foregroundStyle(Ink.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(place.category) · \(distanceString(place.distance, useKm: store.useKg))")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text2)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(width: 160, height: 104, alignment: .leading)
            .background(Ink.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.hairline))
        }
        .buttonStyle(PressableStyle())
    }

    private func placePanel(_ place: TrackFinder.Place) -> some View {
        PremiumCard(glow: Ink.aqua, padding: 16, radius: 26) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: place.symbol, tint: Ink.aqua, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.titleMedium)
                        .foregroundStyle(Ink.text)
                        .lineLimit(2)
                    Text("\(place.category) · \(distanceString(place.distance, useKm: store.useKg)) away")
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                }
                Spacer(minLength: 0)
                RoundIconButton(symbol: "xmark", size: 34) {
                    selection = nil
                    Task { await finder.select(nil, from: nil) }
                }
            }

            HStack(spacing: 0) {
                if let r = finder.route {
                    stat(distanceString(r.distance, useKm: store.useKg), "route")
                    stat(durationText(finder.mode.time(fromWalking: r.expectedTravelTime)), finder.mode.rawValue.lowercased())
                    stat(distanceString(r.distance * 2, useKm: store.useKg), "there & back")
                } else if finder.routeLoading {
                    ProgressView().tint(Ink.aqua).frame(maxWidth: .infinity)
                } else {
                    Text("No route found, but you can still open it in Maps.")
                        .font(.bodySmall)
                        .foregroundStyle(Ink.text2)
                }
            }
            .frame(minHeight: 50)
            .padding(.vertical, 12)

            GradientButton(title: "Start & follow route", symbol: "location.north.line.fill", colors: Brand.aqua) {
                routes.start(finder.mode.activity, guide: PathGuide(finder.route))
            }
            HStack(spacing: 10) {
                OutlineButton(title: "Google Maps", symbol: "map") {
                    if let url = finder.openInGoogleMaps(place) { openURL(url) }
                }
                OutlineButton(title: "Apple Maps", symbol: "applelogo") {
                    finder.openInAppleMaps(place)
                }
            }
            .padding(.top, 10)
        }
    }

    private func livePanel(_ s: RouteTracker.Session) -> some View {
        let cycling = s.type == .cycling
        return PremiumCard(glow: Ink.ember, padding: 16, radius: 26) {
            HStack {
                Overline(routes.isPaused ? (s.autoPaused ? "Auto-paused" : "Paused")
                         : s.testDuration != nil ? "Stamina test" : (s.autoStarted ? "Recording · auto" : "Recording"),
                         color: routes.isPaused ? Ink.gold : Ink.ember)
                if routes.weakSignal {
                    Label("Weak GPS", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(.labelMedium)
                        .foregroundStyle(Ink.gold)
                }
                Spacer()
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: 0) {
                    if let limit = s.testDuration {
                        Text(durationString(max(0, limit - s.moving(at: ctx.date))))
                            .font(.displaySmall)
                            .foregroundStyle(Ink.gold)
                        Text("left · go as far as you can")
                            .font(.labelMedium)
                            .foregroundStyle(Ink.text2)
                    } else {
                        Text(durationString(s.moving(at: ctx.date)))
                            .font(.displaySmall)
                            .foregroundStyle(Ink.text)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 6)

            HStack(spacing: 0) {
                stat(distanceString(s.distance, useKm: store.useKg), "distance")
                if s.type == .hiking {
                    stat("\(Int(s.elevationGain)) m", "climb")
                    stat(s.maxAltitude.map { "\(Int($0)) m" } ?? "–", "altitude")
                } else if cycling {
                    stat(speedString(s.speed, useKm: store.useKg), store.useKg ? "km/h" : "mph")
                    stat("\(Int(s.elevationGain)) m", "climb")
                } else {
                    stat(paceString(s.speed.flatMap { $0 > 0.3 ? 1 / $0 : nil }, useKm: store.useKg),
                         store.useKg ? "pace /km" : "pace /mi")
                    stat(s.steps.formatted(), "steps")
                }
            }
            .padding(.bottom, 14)

            if let guide = s.guide {
                GuideStrip(guide: guide)
                    .padding(.bottom, 10)
            } else if s.points.count > 5, s.testDuration == nil {
                OutlineButton(title: "Take me back the way I came", symbol: "arrow.uturn.backward") { routes.takeMeBack() }
                    .padding(.bottom, 10)
            }
            if connection.offline {
                Text("No internet, so the map may be blank here. Your path is still recorded and guides you back.")
                    .font(.labelMedium)
                    .foregroundStyle(Ink.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
            }

            HStack(spacing: 10) {
                RoundIconButton(symbol: "trash", size: 52, tint: Ink.text2) { confirmDiscard = true }
                RoundIconButton(symbol: routes.isPaused ? "play.fill" : "pause.fill", size: 52) { routes.togglePause() }
                GradientButton(title: "Finish", symbol: "checkmark") {
                    if let done = routes.finish() { store.logRoute(done) }
                }
            }
        }
    }

    private var locationDeniedPanel: some View {
        PremiumCard(padding: 16, radius: 26) {
            Text("Location is off for FitTrack")
                .font(.titleMedium)
                .foregroundStyle(Ink.text)
            Text("Turn on location in Settings to track routes and find tracks near you. You can still search any area above.")
                .font(.bodySmall)
                .foregroundStyle(Ink.text2)
                .padding(.top, 2)
            OutlineButton(title: "Open Settings", symbol: "gear") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .padding(.top, 12)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headlineSmall)
                .foregroundStyle(Ink.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Overline(label)
        }
        .frame(maxWidth: .infinity)
    }

    private func durationText(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded())
        return m < 60 ? "\(max(m, 1)) min" : "\(m / 60) h \(m % 60) min"
    }

    // MARK: Actions

    private func findNearMe() {
        searchFocused = false
        routes.locate()
        guard let here = routes.location?.coordinate else {
            finder.message = routes.access == .allowed
                ? "Getting your location… try again in a moment."
                : "Allow location access, or search an area above."
            return
        }
        areaQuery = ""
        Task {
            await finder.search(around: here, areaName: nil)
            withAnimation { camera = .automatic }
        }
    }

    private func searchArea() {
        searchFocused = false
        Task {
            await finder.searchArea(areaQuery)
            withAnimation { camera = .automatic }
        }
    }

    private func select(_ place: TrackFinder.Place) {
        Task {
            await finder.select(place, from: routes.location?.coordinate)
            if let r = finder.route {
                let rect = r.polyline.boundingMapRect
                let padded = rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.6)
                withAnimation { camera = .rect(padded) }
            } else {
                withAnimation {
                    camera = .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
                }
            }
        }
    }
}

/// Shown on Today while a GPS session is recording.
struct RouteSessionBanner: View {
    @EnvironmentObject var routes: RouteTracker
    @EnvironmentObject var store: WorkoutStore

    var body: some View {
        if let s = routes.session {
            Button {
                store.selectedTab = 2
            } label: {
                PremiumCard(glow: Ink.ember, padding: 16) {
                    HStack(spacing: 14) {
                        IconBadge(symbol: s.type.symbol, tint: Ink.ember, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Overline("GPS tracking", color: Ink.ember)
                            Text("\(s.type.label) · \(distanceString(s.distance, useKm: store.useKg))")
                                .font(.titleMedium)
                                .foregroundStyle(Ink.text)
                        }
                        Spacer()
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(durationString(s.moving(at: ctx.date)))
                                .font(.titleLarge.monospacedDigit())
                                .foregroundStyle(Ink.text)
                        }
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Ink.text3)
                    }
                }
            }
            .buttonStyle(PressableStyle())
        }
    }
}

/// Small non-interactive map of a saved route (Workout detail).
struct RouteMapView: View {
    let coordinates: [CLLocationCoordinate2D]

    var body: some View {
        Map(initialPosition: .automatic, interactionModes: []) {
            MapPolyline(coordinates: coordinates)
                .stroke(LinearGradient(colors: Brand.ember, startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            if let first = coordinates.first, let last = coordinates.last {
                // One marker when the walk ended where it began, so the names don't cover each other.
                let sameSpot = metresBetween(RoutePoint(first), RoutePoint(last)) < 25
                Annotation(sameSpot ? "Start & end" : "Start", coordinate: first) { RouteDot(color: .green) }
                if !sameSpot { Annotation("End", coordinate: last) { RouteDot(color: Ink.ember) } }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Ink.hairlineBright))
    }
}

/// Marks where a route starts or ends.
struct RouteDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
    }
}
