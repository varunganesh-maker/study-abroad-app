import CoreLocation
import Foundation

/// Ranks places for the "For you" tab using your own ratings. Pure logic (no network), so it's
/// unit-tested. The places themselves come from `RecommendationSearch` (Apple Maps).
///
/// How it ranks, in plain words:
/// - Every kind of place (café, beach, museum…) gets a "taste score": the average of your ratings
///   for that kind, pulled a little towards 6.5 when you've only rated one or two.
///   Kinds you haven't rated borrow from the wider group (food, sights, nightlife).
/// - Closer places get a small boost. Chains (the same name showing up more than once) get a small
///   penalty, and never count as hidden gems.
/// - Places you've already been to (within 150 m, or the same name nearby) are left out.
/// - Reasons are built from your own ratings: "Similar to AP Bakery, which you rated 9.2".
///   No AI writes them.
enum Recommender {
    enum Section: String, CaseIterable, Identifiable {
        case food, sights, nightlife, dayTrips, hiddenGems
        var id: String { rawValue }

        var title: String {
            switch self {
            case .food: "Food"
            case .sights: "Sights"
            case .nightlife: "Nightlife"
            case .dayTrips: "Day trips"
            case .hiddenGems: "Hidden gems"
            }
        }
    }

    /// A place Apple Maps found.
    struct Candidate: Equatable {
        var name: String
        /// Apple's category id, e.g. "MKPOICategoryCafe". Empty if Apple didn't say.
        var category: String
        var latitude: Double
        var longitude: Double
        /// True when it came from the day-trip search (40-250 km out).
        var isDayTrip = false
        /// What the day-trip search was looking for ("Waterfall"), used when Apple gives no category.
        var searchLabel = ""

        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    /// One of your rated places.
    struct Rated: Equatable {
        var name: String
        var category: String
        var rating: Double
        var latitude: Double
        var longitude: Double

        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    struct Pick: Identifiable, Equatable {
        var candidate: Candidate
        var section: Section
        var score: Double
        /// "Café · 1.2 km away" / "National park · Day trip from Melbourne"
        var kindLine: String
        /// "Similar to AP Bakery, which you rated 9.2". Nil when no rating backs it up.
        var reason: String?

        var id: String { "\(candidate.name)|\(candidate.latitude)|\(candidate.longitude)" }
    }

    struct SectionPicks: Identifiable, Equatable {
        var section: Section
        var picks: [Pick]
        var id: Section { section }
    }

    struct Result: Equatable {
        /// "Worth the detour": the best pick overall.
        var top: Pick?
        var sections: [SectionPicks]
        /// "Inspired by your café & beach ratings", or a nudge to rate places.
        var insight: String

        var isEmpty: Bool { top == nil && sections.allSatisfy { $0.picks.isEmpty } }

        func picks(in section: Section) -> [Pick] {
            sections.first { $0.section == section }?.picks ?? []
        }
    }

    static let neutral = 6.5
    static let perSection = 6
    static let alreadyBeenMeters = 150.0
    static let hiddenGemMinKm = 2.5
    static let hiddenGemMaxKm = 25.0

    // MARK: Taste

    /// Your average rating for one kind of place, pulled towards 6.5 by `weight` imaginary
    /// ratings so one lucky 10 doesn't take over. Nil if you haven't rated any.
    static func taste(for category: String, ratings: [Rated], weight: Double = 1) -> Double? {
        let matching = ratings.filter { !category.isEmpty && $0.category == category }
        guard !matching.isEmpty else { return nil }
        let sum = matching.reduce(0) { $0 + $1.rating }
        return (sum + neutral * weight) / (Double(matching.count) + weight)
    }

    /// Taste for a kind, falling back to its group (food / sights / nightlife), then neutral.
    static func score(category: String, ratings: [Rated]) -> Double {
        if let own = taste(for: category, ratings: ratings) { return own }
        if let group = PlaceKind.group(category) {
            let inGroup = ratings.filter { PlaceKind.group($0.category) == group }
            if !inGroup.isEmpty {
                let sum = inGroup.reduce(0) { $0 + $1.rating }
                return (sum + neutral * 2) / (Double(inGroup.count) + 2)
            }
        }
        return neutral
    }

    /// "Similar to AP Bakery, which you rated 9.2" when you rated the same kind of place 7 or more.
    static func reason(for category: String, ratings: [Rated]) -> String? {
        guard !category.isEmpty,
              let best = ratings.filter({ $0.category == category && $0.rating >= 7 })
                  .max(by: { $0.rating < $1.rating }),
              !best.name.isEmpty
        else { return nil }
        return "Similar to \(best.name), which you rated \(format(best.rating))"
    }

    /// "Inspired by your café & beach ratings": your two best-rated kinds (7 or more).
    static func insight(ratings: [Rated]) -> String {
        struct KindTaste {
            let kind: String
            let taste: Double
        }
        let kinds: Set<String> = Set(ratings.map(\.category)).filter { !PlaceKind.name($0).isEmpty }
        var tastes: [KindTaste] = []
        for kind in kinds {
            if let value = taste(for: kind, ratings: ratings), value >= 7 {
                tastes.append(KindTaste(kind: kind, taste: value))
            }
        }
        tastes.sort { (a: KindTaste, b: KindTaste) -> Bool in
            if a.taste != b.taste { return a.taste > b.taste }
            return a.kind < b.kind
        }
        let liked: [String] = tastes.prefix(2).map { PlaceKind.name($0.kind).lowercased() }
        if liked.isEmpty {
            return ratings.isEmpty
                ? "Rate places you visit and these picks get more like you."
                : "Rate a few more places to sharpen these picks."
        }
        return "Inspired by your \(liked.joined(separator: " & ")) ratings"
    }

    // MARK: Ranking

    /// - Parameters:
    ///   - center: the city centre (or where you are now).
    ///   - nearYou: true when `center` is your current location ("1.2 km away"), false for a
    ///     searched city ("1.2 km from the centre").
    ///   - cityName: for day trips: "Day trip from Melbourne".
    ///   - skipNames: places already on your want-to-go list are still shown; pass names to hide.
    static func rank(candidates: [Candidate], ratings: [Rated], center: CLLocationCoordinate2D,
                     nearYou: Bool, cityName: String, skipNames: Set<String> = []) -> Result {
        // Chains: the same name appearing more than once.
        var nameCounts: [String: Int] = [:]
        for candidate in candidates { nameCounts[key(candidate.name), default: 0] += 1 }

        // One entry per name (the closest), minus places you've already been to.
        var seen = Set<String>()
        let unique = candidates
            .sorted { km(center, $0.coordinate) < km(center, $1.coordinate) }
            .filter { candidate in
                let name = key(candidate.name)
                guard !name.isEmpty, !skipNames.contains(name), seen.insert(name).inserted else { return false }
                return !alreadyBeen(candidate, ratings: ratings)
            }

        var buckets: [Section: [Pick]] = [:]
        var gemPool: [Pick] = []
        for candidate in unique {
            let distance = km(center, candidate.coordinate)
            let isChain = (nameCounts[key(candidate.name)] ?? 0) > 1
            var points = score(category: candidate.category, ratings: ratings)
            if isChain { points -= 0.5 }
            let section: Section
            if candidate.isDayTrip {
                guard distance >= 40 else { continue }
                section = .dayTrips
            } else {
                guard let group = PlaceKind.group(candidate.category) else { continue }
                switch group {
                case .food: section = .food
                case .sights: section = .sights
                case .nightlife: section = .nightlife
                }
                points += max(0, 0.5 - distance / 20) // up to +0.5 for places close by
            }
            var kindName = PlaceKind.name(candidate.category)
            if kindName.isEmpty { kindName = candidate.searchLabel.isEmpty ? "Place" : candidate.searchLabel }
            let whereText: String
            if section == .dayTrips {
                whereText = "Day trip from \(cityName)"
            } else {
                whereText = formatKm(distance) + (nearYou ? " away" : " from the centre")
            }
            let pick = Pick(candidate: candidate, section: section, score: points,
                            kindLine: "\(kindName) · \(whereText)",
                            reason: reason(for: candidate.category, ratings: ratings))
            if section != .dayTrips, !isChain, PlaceKind.canBeHiddenGem(candidate.category),
               (hiddenGemMinKm...hiddenGemMaxKm).contains(distance) {
                gemPool.append(pick)
            }
            buckets[section, default: []].append(pick)
        }

        func best(_ picks: [Pick]) -> [Pick] {
            picks.sorted { (a: Pick, b: Pick) -> Bool in
                if a.score != b.score { return a.score > b.score }
                return a.candidate.name < b.candidate.name
            }
        }

        // Top pick: the best-scoring place, preferring one your ratings back up.
        let everything = best(buckets.values.flatMap { $0 })
        let top = everything.first { $0.reason != nil } ?? everything.first

        var used: Set<String> = []
        if let top { used.insert(top.id) }
        var sections: [SectionPicks] = []
        for section in [Section.food, .sights, .nightlife, .dayTrips] {
            let picks = Array(best(buckets[section] ?? []).filter { !used.contains($0.id) }.prefix(perSection))
            used.formUnion(picks.map(\.id))
            sections.append(SectionPicks(section: section, picks: picks))
        }
        // Hidden gems: quieter, non-chain places out of the centre that didn't make the lists above.
        let gems = best(gemPool).filter { !used.contains($0.id) }.prefix(perSection).map { pick -> Pick in
            var gem = pick
            gem.section = .hiddenGems
            return gem
        }
        sections.append(SectionPicks(section: .hiddenGems, picks: Array(gems)))

        return Result(top: top, sections: sections, insight: insight(ratings: ratings))
    }

    // MARK: Helpers

    static func alreadyBeen(_ candidate: Candidate, ratings: [Rated]) -> Bool {
        ratings.contains { rated in
            let distance = km(rated.coordinate, candidate.coordinate) * 1000
            if distance <= alreadyBeenMeters { return true }
            return !rated.name.isEmpty && key(rated.name) == key(candidate.name) && distance <= 1000
        }
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func km(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        PlaceDetails.meters(a, b) / 1000
    }

    /// "350 m", "1.2 km", "85 km"
    static func formatKm(_ km: Double) -> String {
        if km < 1 { return "\(max(50, Int((km * 1000 / 50).rounded()) * 50)) m" }
        if km < 10 { return "\((km * 10).rounded() / 10) km" }
        return "\(Int(km.rounded())) km"
    }

    /// 9.2, 9 → "9.0"
    static func format(_ rating: Double) -> String {
        String(format: "%.1f", rating)
    }
}
