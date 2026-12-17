import CoreLocation
import MapKit
import SwiftData
import UIKit

/// Finds places for "For you" with Apple Maps search (MapKit). Free, no API key, no server, and
/// nothing about you is sent: only a city's coordinates and words like "cafe".
/// The ranking itself is `Recommender`.
@MainActor
enum RecommendationSearch {
    /// The city "For you" is showing.
    struct Target: Equatable {
        /// "Melbourne"
        var name: String
        /// "Melbourne, Australia"
        var title: String
        var center: CLLocationCoordinate2D
        /// True when it's where you are right now (distances say "away", not "from the centre").
        var nearYou: Bool

        static func == (a: Target, b: Target) -> Bool {
            a.title == b.title && a.nearYou == b.nearYou
                && a.center.latitude == b.center.latitude && a.center.longitude == b.center.longitude
        }
    }

    // MARK: Which city

    /// The city you're in now: "Sydney, Australia" (Sydney's suburbs count as Sydney).
    static func currentCity(_ location: CLLocation) async -> Target {
        var name = "Near you"
        var country: String?
        if let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first {
            name = mark.locality ?? mark.subAdministrativeArea ?? name
            country = mark.country
        }
        if let known = KnownCity.match(location.coordinate) {
            name = known.name
            country = known.country
        }
        return Target(name: name, title: [name, country].compactMap { $0 }.joined(separator: ", "),
                      center: location.coordinate, nearYou: true)
    }

    /// A city you typed ("Melbourne", "Byron Bay"). Nil if Apple Maps can't find it.
    static func findCity(_ text: String) async -> Target? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .address
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let mark = item.placemark
        let name = KnownCity.match(mark.coordinate)?.name ?? mark.locality ?? item.name ?? query
        return Target(name: name, title: [name, mark.country].compactMap { $0 }.joined(separator: ", "),
                      center: mark.coordinate, nearYou: false)
    }

    // MARK: Places

    /// Searched cities, kept while the app is open so switching back doesn't search again
    /// (Apple limits how many searches an app can make per minute).
    private static var cache: [String: [Recommender.Candidate]] = [:]

    /// Everything nearby worth ranking: food, sights and nightlife within ~5 km, quieter spots up to
    /// ~25 km out (for hidden gems), and day trips 40-250 km out.
    static func candidates(around center: CLLocationCoordinate2D) async -> [Recommender.Candidate] {
        let cacheKey = String(format: "%.2f,%.2f", center.latitude, center.longitude)
        if let cached = cache[cacheKey] { return cached }

        var all: [Recommender.Candidate] = []
        await withTaskGroup(of: [Recommender.Candidate].self) { group in
            for kind in [PlaceKind.Group.food, .sights, .nightlife] {
                group.addTask { await nearby(center, categories: PlaceKind.categories(in: kind)) }
            }
            for query in ["cafe", "bakery", "park", "beach", "museum"] {
                group.addTask { await search(query, around: center, spanKm: 50, dayTrip: false) }
            }
            for query in ["national park", "beach", "winery", "waterfall", "lookout"] {
                group.addTask { await search(query, around: center, spanKm: 500, dayTrip: true) }
            }
            for await found in group { all += found }
        }
        if !all.isEmpty { cache[cacheKey] = all }
        return all
    }

    private static func nearby(_ center: CLLocationCoordinate2D,
                               categories: [MKPointOfInterestCategory]) async -> [Recommender.Candidate] {
        let request = MKLocalPointsOfInterestRequest(center: center, radius: 5_000)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: categories)
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        return items.map { candidate($0, dayTrip: false, label: "") }
    }

    private static func search(_ query: String, around center: CLLocationCoordinate2D, spanKm: Double,
                               dayTrip: Bool) async -> [Recommender.Candidate] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: spanKm * 1000,
                                            longitudinalMeters: spanKm * 1000)
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        let label = query.prefix(1).uppercased() + query.dropFirst()
        return items.map { candidate($0, dayTrip: dayTrip, label: label) }
    }

    private static func candidate(_ item: MKMapItem, dayTrip: Bool, label: String) -> Recommender.Candidate {
        let c = item.placemark.coordinate
        return Recommender.Candidate(name: item.name ?? "", category: item.pointOfInterestCategory?.rawValue ?? "",
                                     latitude: c.latitude, longitude: c.longitude,
                                     isDayTrip: dayTrip, searchLabel: label)
    }

    // MARK: Your ratings

    /// Rated places saved before the app remembered what kind of place they were get their kind
    /// looked up once (the nearest place within 75 m, the same way visits are named).
    static func fillMissingKinds(_ visits: [Visit], context: ModelContext) async {
        let missing = visits.filter { $0.categoryRaw.isEmpty && $0.rating != nil }.prefix(20)
        for visit in missing {
            let request = MKLocalPointsOfInterestRequest(center: visit.coordinate, radius: 75)
            guard let items = try? await MKLocalSearch(request: request).start().mapItems else { continue }
            let here = CLLocation(latitude: visit.latitude, longitude: visit.longitude)
            let nearest = items.min { a, b in
                let ca = a.placemark.coordinate, cb = b.placemark.coordinate
                return CLLocation(latitude: ca.latitude, longitude: ca.longitude).distance(from: here)
                    < CLLocation(latitude: cb.latitude, longitude: cb.longitude).distance(from: here)
            }
            if let category = nearest?.pointOfInterestCategory?.rawValue { visit.categoryRaw = category }
        }
        if !missing.isEmpty { try? context.save() }
    }

    // MARK: Pictures

    /// A street-level Look Around picture of the place if Apple has one, otherwise a map of it.
    static func picture(of coordinate: CLLocationCoordinate2D, size: CGSize) async -> UIImage? {
        if let scene = try? await MKLookAroundSceneRequest(coordinate: coordinate).scene {
            let options = MKLookAroundSnapshotter.Options()
            options.size = size
            if let shot = try? await MKLookAroundSnapshotter(scene: scene, options: options).snapshot {
                return shot.image
            }
        }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 1_500, longitudinalMeters: 1_500)
        options.size = size
        options.pointOfInterestFilter = .includingAll
        return try? await MKMapSnapshotter(options: options).start().image
    }

    /// Opens the place in Apple Maps (directions, hours, photos, reviews live there).
    static func openInMaps(name: String, coordinate: CLLocationCoordinate2D) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        item.openInMaps()
    }
}
