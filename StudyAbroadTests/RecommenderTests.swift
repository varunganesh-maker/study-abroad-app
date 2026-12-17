import CoreLocation
import Foundation
import MapKit
import Testing
@testable import StudyAbroad

/// "For you" ranking: taste from your ratings, plain reasons, already-been, chains, hidden gems,
/// day trips. No network: places are made up here.
struct RecommenderTests {
    private let center = CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631) // Melbourne
    private let cafe = MKPointOfInterestCategory.cafe.rawValue
    private let bakery = MKPointOfInterestCategory.bakery.rawValue
    private let beach = MKPointOfInterestCategory.beach.rawValue
    private let museum = MKPointOfInterestCategory.museum.rawValue
    private let bar = MKPointOfInterestCategory.nightlife.rawValue
    private let stadium = MKPointOfInterestCategory.stadium.rawValue

    /// A place `km` kilometres north of the centre (1 degree of latitude is about 111 km).
    private func place(_ name: String, _ category: String, km: Double, dayTrip: Bool = false) -> Recommender.Candidate {
        Recommender.Candidate(name: name, category: category, latitude: center.latitude + km / 111,
                              longitude: center.longitude, isDayTrip: dayTrip, searchLabel: dayTrip ? "Waterfall" : "")
    }

    private func rated(_ name: String, _ category: String, _ rating: Double, km: Double = 500) -> Recommender.Rated {
        Recommender.Rated(name: name, category: category, rating: rating,
                          latitude: center.latitude + km / 111, longitude: center.longitude)
    }

    private func rank(_ candidates: [Recommender.Candidate], _ ratings: [Recommender.Rated] = []) -> Recommender.Result {
        Recommender.rank(candidates: candidates, ratings: ratings, center: center, nearYou: true, cityName: "Melbourne")
    }

    @Test func kindsYouRateHighlyComeFirst() {
        let ratings = [rated("AP Bakery", bakery, 9.2), rated("Some Museum", museum, 3)]
        let result = rank([place("Museum A", museum, km: 1), place("Baker B", bakery, km: 1)], ratings)
        #expect(result.top?.candidate.name == "Baker B")
        #expect(result.top?.reason == "Similar to AP Bakery, which you rated 9.2")
    }

    @Test func reasonsOnlyComeFromRatingsOfSevenOrMore() {
        #expect(Recommender.reason(for: cafe, ratings: [rated("Meh Café", cafe, 6.9)]) == nil)
        #expect(Recommender.reason(for: cafe, ratings: [rated("Good Café", cafe, 7)]) == "Similar to Good Café, which you rated 7.0")
        #expect(Recommender.reason(for: "", ratings: [rated("No kind", "", 9)]) == nil)
    }

    @Test func oneRatingIsPulledTowardsTheMiddle() {
        let taste = Recommender.taste(for: cafe, ratings: [rated("A", cafe, 10)])
        #expect(taste == (10 + 6.5) / 2)
        #expect(Recommender.taste(for: museum, ratings: [rated("A", cafe, 10)]) == nil)
    }

    @Test func unratedKindsBorrowFromTheirGroup() {
        // You love bakeries; a café (also food) scores above neutral, a museum stays neutral.
        let ratings = [rated("AP Bakery", bakery, 10), rated("Lune", bakery, 10)]
        #expect(Recommender.score(category: cafe, ratings: ratings) > Recommender.neutral)
        #expect(Recommender.score(category: museum, ratings: ratings) == Recommender.neutral)
    }

    @Test func placesYouHaveBeenToAreLeftOut() {
        let ratings = [rated("AP Bakery", bakery, 9, km: 1)]
        let result = rank([place("Right there", cafe, km: 1.05), place("AP Bakery", bakery, km: 1.5),
                           place("New spot", cafe, km: 3)], ratings)
        let names = result.sections.flatMap(\.picks).map(\.candidate.name) + [result.top?.candidate.name ?? ""]
        #expect(!names.contains("Right there"))
        #expect(!names.contains("AP Bakery"))
        #expect(names.contains("New spot"))
    }

    @Test func eachPlaceAppearsOnce() {
        let result = rank([place("Gem Café", cafe, km: 5), place("Beach", beach, km: 6), place("Bar", bar, km: 1)])
        let ids = result.sections.flatMap(\.picks).map(\.id) + [result.top?.id].compactMap { $0 }
        #expect(ids.count == Set(ids).count)
        #expect(ids.count == 3)
    }

    @Test func chainsAreNeverHiddenGems() {
        let candidates = [place("Chain Coffee", cafe, km: 5), place("Chain Coffee", cafe, km: 8),
                          place("Tiny Café", cafe, km: 6),
                          // fill the Food list so gems are what's left over
                          place("F1", cafe, km: 0.2), place("F2", cafe, km: 0.3), place("F3", cafe, km: 0.4),
                          place("F4", cafe, km: 0.5), place("F5", cafe, km: 0.6), place("F6", cafe, km: 0.7),
                          place("F7", cafe, km: 0.8)]
        let gems = rank(candidates).picks(in: .hiddenGems).map(\.candidate.name)
        #expect(gems.contains("Tiny Café"))
        #expect(!gems.contains("Chain Coffee"))
    }

    @Test func hiddenGemsAreOutOfTheCentreAndQuiet() {
        #expect(PlaceKind.canBeHiddenGem(cafe))
        #expect(!PlaceKind.canBeHiddenGem(stadium))
        let many = (1...8).map { place("Close \($0)", cafe, km: 0.1 * Double($0)) }
        let result = rank(many + [place("Stadium", stadium, km: 5), place("Far café", cafe, km: 40)])
        #expect(result.picks(in: .hiddenGems).isEmpty) // too close, a stadium, or too far
    }

    @Test func dayTripsNeedToBeAtLeast40KmAway() {
        let result = rank([place("Falls", "", km: 90, dayTrip: true), place("Too close", "", km: 10, dayTrip: true)])
        let trips = (result.picks(in: .dayTrips) + [result.top].compactMap { $0 }).filter { $0.section == .dayTrips }
        #expect(trips.map(\.candidate.name) == ["Falls"])
        #expect(trips.first?.kindLine == "Waterfall · Day trip from Melbourne")
    }

    @Test func unknownKindsOutsideDayTripsAreSkipped() {
        #expect(rank([place("Mystery", "", km: 1)]).isEmpty)
    }

    @Test func kindLineSaysHowFar() {
        let pick = rank([place("Close Café", cafe, km: 1.2)]).top
        #expect(pick?.kindLine == "Café · 1.2 km away")
        let searched = Recommender.rank(candidates: [place("Close Café", cafe, km: 0.3)], ratings: [], center: center,
                                        nearYou: false, cityName: "Melbourne").top
        #expect(searched?.kindLine == "Café · 300 m from the centre")
    }

    @Test func distancesReadNaturally() {
        #expect(Recommender.formatKm(0.01) == "50 m")
        #expect(Recommender.formatKm(0.34) == "350 m")
        #expect(Recommender.formatKm(2.345) == "2.3 km")
        #expect(Recommender.formatKm(85.4) == "85 km")
    }

    @Test func insightNamesYourFavouriteKinds() {
        #expect(Recommender.insight(ratings: []) == "Rate places you visit and these picks get more like you.")
        #expect(Recommender.insight(ratings: [rated("Meh", museum, 4)]) == "Rate a few more places to sharpen these picks.")
        let ratings = [rated("A", cafe, 9), rated("B", cafe, 9), rated("C", beach, 9.5), rated("D", museum, 8)]
        #expect(Recommender.insight(ratings: ratings) == "Inspired by your café & beach ratings")
    }

    @Test func atMostSixPerSection() {
        let lots = (1...20).map { place("Café \($0)", cafe, km: 0.1 * Double($0)) }
        #expect(rank(lots).picks(in: .food).count == Recommender.perSection)
    }
}
