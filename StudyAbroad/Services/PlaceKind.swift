import MapKit

/// The kinds of place Apple Maps knows about that the "For you" tab uses, with friendly names
/// and which recommendation section each one belongs to.
///
/// Kinds are stored as Apple's own category ids (e.g. "MKPOICategoryCafe") so a visit's kind,
/// a recommendation's kind and a want-to-go place's kind can be compared as plain text.
enum PlaceKind {
    enum Group: String {
        case food, sights, nightlife
    }

    private struct Info {
        let name: String
        let group: Group
        /// Quieter, local kinds of place that can be a hidden gem (not stadiums or zoos).
        let canBeHiddenGem: Bool
    }

    private static let table: [MKPointOfInterestCategory: Info] = [
        .restaurant: Info(name: "Restaurant", group: .food, canBeHiddenGem: true),
        .cafe: Info(name: "Café", group: .food, canBeHiddenGem: true),
        .bakery: Info(name: "Bakery", group: .food, canBeHiddenGem: true),
        .foodMarket: Info(name: "Food market", group: .food, canBeHiddenGem: true),
        .nightlife: Info(name: "Bar", group: .nightlife, canBeHiddenGem: false),
        .brewery: Info(name: "Brewery", group: .nightlife, canBeHiddenGem: true),
        .winery: Info(name: "Winery", group: .nightlife, canBeHiddenGem: true),
        .theater: Info(name: "Theatre", group: .nightlife, canBeHiddenGem: false),
        .museum: Info(name: "Museum", group: .sights, canBeHiddenGem: true),
        .park: Info(name: "Park", group: .sights, canBeHiddenGem: true),
        .beach: Info(name: "Beach", group: .sights, canBeHiddenGem: true),
        .nationalPark: Info(name: "National park", group: .sights, canBeHiddenGem: true),
        .marina: Info(name: "Marina", group: .sights, canBeHiddenGem: true),
        .library: Info(name: "Library", group: .sights, canBeHiddenGem: true),
        .aquarium: Info(name: "Aquarium", group: .sights, canBeHiddenGem: false),
        .zoo: Info(name: "Zoo", group: .sights, canBeHiddenGem: false),
        .amusementPark: Info(name: "Amusement park", group: .sights, canBeHiddenGem: false),
        .stadium: Info(name: "Stadium", group: .sights, canBeHiddenGem: false),
    ]

    private static func info(_ raw: String) -> Info? {
        table[MKPointOfInterestCategory(rawValue: raw)]
    }

    /// "Café". Empty for kinds the app doesn't know.
    static func name(_ raw: String) -> String { info(raw)?.name ?? "" }

    static func group(_ raw: String) -> Group? { info(raw)?.group }

    static func canBeHiddenGem(_ raw: String) -> Bool { info(raw)?.canBeHiddenGem ?? false }

    /// Every kind in a group, for asking Apple Maps for places.
    static func categories(in group: Group) -> [MKPointOfInterestCategory] {
        table.filter { $0.value.group == group }.map(\.key)
    }

    /// Every kind that can be a hidden gem.
    static var hiddenGemCategories: [MKPointOfInterestCategory] {
        table.filter { $0.value.canBeHiddenGem }.map(\.key)
    }
}
