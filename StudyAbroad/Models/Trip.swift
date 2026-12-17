import CoreLocation
import Foundation
import SwiftData

// Trips (Figma "Trips" page, Dec 2026). A trip has legs (cities or road-trip stops), a day-by-day
// itinerary, and highlights (anything you starred). Memories aren't copied into a trip: a memory
// belongs to a trip when its date falls inside the trip's dates (see TripSorter).
//
// Like MemoryEntry, every property has a default, there are no unique constraints and the models
// point at each other by `tripID` instead of SwiftData relationships, so iCloud sync can be
// switched on later without a migration.

/// One trip, e.g. "Melbourne & Great Ocean Road", Feb 14-18.
@Model
final class Trip {
    var id: UUID = UUID()
    var name: String = ""
    /// First day of the trip (any time on that day).
    var startDate: Date = Date.now
    /// Last day of the trip, inclusive (any time on that day).
    var endDate: Date = Date.now
    /// Photos `localIdentifier` of the cover photo; "" = none picked yet.
    var coverAssetID: String = ""
    /// See `CoverStyle`.
    var coverStyleRaw: String = CoverStyle.photoAndMap.rawValue
    /// The "Places" line on New trip, as typed, e.g. "Melbourne, Torquay, Port Campbell".
    var placesText: String = ""
    /// Who you're travelling with, one name per line.
    var companionsText: String = ""
    var createdAt: Date = Date.now

    /// How the cover card looks: photo with a mini route map on top (default), or just one of them.
    enum CoverStyle: String, CaseIterable, Codable {
        case photoAndMap, photo, map

        var label: String {
            switch self {
            case .photoAndMap: "Photo + route map"
            case .photo: "Photo only"
            case .map: "Map only"
            }
        }
    }

    init(name: String, startDate: Date, endDate: Date) {
        self.name = name
        self.startDate = startDate
        self.endDate = max(startDate, endDate)
    }

    var coverStyle: CoverStyle {
        get { CoverStyle(rawValue: coverStyleRaw) ?? .photoAndMap }
        set { coverStyleRaw = newValue.rawValue }
    }

    var companions: [String] {
        get { companionsText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set { companionsText = newValue.joined(separator: "\n") }
    }

    var span: TripSpan { TripSpan(start: startDate, end: endDate) }
}

/// One stop on a trip: a city you stay in, or a road-trip stop. Ordered by `order`.
@Model
final class TripLeg {
    var tripID: UUID = UUID()
    var order: Int = 0
    /// e.g. "Melbourne" or "Twelve Apostles".
    var name: String = ""
    /// State or region, e.g. "Victoria" (shown on the trip card: "Victoria, Australia").
    var region: String = ""
    var country: String = ""
    /// ISO code, e.g. "AU". Picks the leg's default theme in Moments.
    var countryCode: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    var startDate: Date = Date.now
    var endDate: Date = Date.now
    /// A quick stop on a road trip rather than somewhere you stay.
    var isStop: Bool = false
    /// Moments theme for this leg ("" = pick from the country).
    var themeRaw: String = ""

    init(tripID: UUID, order: Int, name: String, coordinate: CLLocationCoordinate2D, startDate: Date, endDate: Date) {
        self.tripID = tripID
        self.order = order
        self.name = name
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.startDate = startDate
        self.endDate = max(startDate, endDate)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var span: TripSpan { TripSpan(start: startDate, end: endDate) }
}

/// One block on a day of the itinerary. Future days are plans; today and past days are a log,
/// where each event can hold the photos you took (`photoKeys`, Photos ids, never copies).
@Model
final class ItineraryItem {
    var id: UUID = UUID()
    var tripID: UUID = UUID()
    var start: Date = Date.now
    var end: Date = Date.now
    /// What you typed, e.g. "Brunch at Higher Ground".
    var title: String = ""
    var placeName: String = ""
    var latitude: Double?
    var longitude: Double?
    var note: String = ""
    /// Photos ids attached to this event, one per line.
    var photoKeysText: String = ""
    /// Set when the plan came from the Want to go list.
    var fromWantToGo: Bool = false

    init(tripID: UUID, start: Date, end: Date, title: String) {
        self.tripID = tripID
        self.start = start
        self.end = max(end, start)
        self.title = title
    }

    var photoKeys: [String] {
        get { photoKeysText.split(separator: "\n").map(String.init) }
        set { photoKeysText = newValue.joined(separator: "\n") }
    }
}

/// Something you starred on a trip: a memory, an itinerary event or a whole day.
@Model
final class TripHighlight {
    var tripID: UUID = UUID()
    var kindRaw: String = Kind.memory.rawValue
    /// Memory key, itinerary item id, or the day as "yyyy-MM-dd".
    var key: String = ""
    var addedAt: Date = Date.now

    enum Kind: String, Codable { case memory, event, day }

    init(tripID: UUID, kind: Kind, key: String) {
        self.tripID = tripID
        self.kindRaw = kind.rawValue
        self.key = key
    }

    var kind: Kind { Kind(rawValue: kindRaw) ?? .memory }
}

/// The one handwritten line on a logged day of the itinerary, e.g. "The city woke up slowly today."
@Model
final class TripDayNote {
    var tripID: UUID = UUID()
    /// The day as "yyyy-MM-dd".
    var dayKey: String = ""
    var text: String = ""

    init(tripID: UUID, dayKey: String, text: String) {
        self.tripID = tripID
        self.dayKey = dayKey
        self.text = text
    }
}
