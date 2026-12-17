import CoreLocation
import Foundation
import SwiftData

/// A place you bookmarked on "For you" to go to later (the want-to-go list).
/// Every property has a default and there are no unique constraints, so iCloud sync can be
/// switched on later without a migration (same as MemoryEntry).
@Model
final class WantToGoPlace {
    var name: String = ""
    /// Apple's category id, e.g. "MKPOICategoryCafe" (see PlaceKind).
    var categoryRaw: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    /// The city you were looking at when you saved it, e.g. "Melbourne".
    var city: String = ""
    var addedAt: Date = Date.now

    init(name: String, category: String, coordinate: CLLocationCoordinate2D, city: String) {
        self.name = name
        self.categoryRaw = category
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.city = city
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Same name within 1 km counts as the same place.
    func matches(name other: String, coordinate point: CLLocationCoordinate2D) -> Bool {
        Recommender.key(name) == Recommender.key(other) && PlaceDetails.meters(coordinate, point) <= 1_000
    }
}
