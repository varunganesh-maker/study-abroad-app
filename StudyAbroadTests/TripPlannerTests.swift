import CoreLocation
import Foundation
import Testing
@testable import StudyAbroad

/// Trip dates, sorting memories into legs, the 24-hour itinerary grid and typed plan times.
struct TripPlannerTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0, month: Int = 2) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
    }

    private let melbourne = CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631)
    private let apostles = CLLocationCoordinate2D(latitude: -38.6621, longitude: 143.1051)

    // MARK: Spans and status

    @Test func spanIncludesWholeFirstAndLastDay() {
        let span = TripSpan(start: date(14, 15), end: date(18, 9))
        #expect(span.contains(date(14, 0, 5), calendar: calendar))
        #expect(span.contains(date(18, 23, 59), calendar: calendar))
        #expect(!span.contains(date(13, 23, 59), calendar: calendar))
        #expect(!span.contains(date(19, 0, 0), calendar: calendar))
        #expect(span.days(calendar: calendar).count == 5)
    }

    @Test func statusSplitsCurrentUpcomingPast() {
        let span = TripSpan(start: date(14), end: date(18))
        #expect(TripStatus.of(span, now: date(16), calendar: calendar) == .current)
        #expect(TripStatus.of(span, now: date(10), calendar: calendar) == .upcoming)
        #expect(TripStatus.of(span, now: date(20), calendar: calendar) == .past)
    }

    @Test func futureDaysArePlansTodayAndPastAreLogs() {
        let now = date(16, 10)
        #expect(ItineraryMode.of(day: date(17, 0), now: now, calendar: calendar) == .plan)
        #expect(ItineraryMode.of(day: date(16, 23), now: now, calendar: calendar) == .log)
        #expect(ItineraryMode.of(day: date(14), now: now, calendar: calendar) == .log)
    }

    // MARK: Sorting memories into legs

    private var legs: [TripSorter.Leg] {
        [TripSorter.Leg(index: 0, span: TripSpan(start: date(14), end: date(16)), coordinate: melbourne),
         TripSorter.Leg(index: 1, span: TripSpan(start: date(16), end: date(18)), coordinate: apostles)]
    }

    @Test func memoryGoesToTheLegCoveringItsDay() {
        #expect(TripSorter.legIndex(date: date(15), coordinate: nil, legs: legs, calendar: calendar) == 0)
        #expect(TripSorter.legIndex(date: date(17), coordinate: nil, legs: legs, calendar: calendar) == 1)
    }

    @Test func travelDayPicksTheCloserLeg() {
        let nearApostles = CLLocationCoordinate2D(latitude: -38.6, longitude: 143.2)
        #expect(TripSorter.legIndex(date: date(16, 9), coordinate: melbourne, legs: legs, calendar: calendar) == 0)
        #expect(TripSorter.legIndex(date: date(16, 18), coordinate: nearApostles, legs: legs, calendar: calendar) == 1)
    }

    @Test func dayOutsideEveryLegGoesToTheNearestInTime() {
        let gappy = [TripSorter.Leg(index: 0, span: TripSpan(start: date(14), end: date(14)), coordinate: melbourne),
                     TripSorter.Leg(index: 1, span: TripSpan(start: date(18), end: date(18)), coordinate: apostles)]
        #expect(TripSorter.legIndex(date: date(15), coordinate: nil, legs: gappy, calendar: calendar) == 0)
        #expect(TripSorter.legIndex(date: date(17, 20), coordinate: nil, legs: gappy, calendar: calendar) == 1)
        #expect(TripSorter.legIndex(date: date(15), coordinate: nil, legs: [], calendar: calendar) == nil)
    }

    // MARK: 24-hour day grid

    @Test func gridCoversAllTwentyFourHours() {
        let grid = DayGrid(hourHeight: 50)
        #expect(grid.totalHeight == 1200)
        #expect(grid.y(for: date(15, 0), on: date(15), calendar: calendar) == 0)
        #expect(grid.y(for: date(15, 6, 30), on: date(15), calendar: calendar) == 325)
        #expect(grid.y(for: date(16, 2), on: date(15), calendar: calendar) == 1200)
    }

    @Test func eventsBecomeBlocksAndOverlapsShareTheWidth() {
        let grid = DayGrid(hourHeight: 60, minimumMinutes: 30)
        let blocks = grid.layout([
            (date(15, 9), date(15, 11)),
            (date(15, 10), date(15, 10, 10)),  // overlaps the first, too short -> 30 min
            (date(15, 13), date(15, 14)),      // on its own
        ], on: date(15), calendar: calendar)
        #expect(blocks[0] == DayGrid.Block(y: 540, height: 120, column: 0, columns: 2))
        #expect(blocks[1] == DayGrid.Block(y: 600, height: 30, column: 1, columns: 2))
        #expect(blocks[2] == DayGrid.Block(y: 780, height: 60, column: 0, columns: 1))
    }

    @Test func lateNightEventIsCutAtMidnight() {
        let grid = DayGrid(hourHeight: 60)
        let block = grid.layout([(date(15, 23), date(16, 2))], on: date(15), calendar: calendar)[0]
        #expect(block.y == 1380)
        #expect(block.height == 60)
    }

    @Test func tapPositionSnapsToQuarterHours() {
        let grid = DayGrid(hourHeight: 60)
        #expect(grid.time(atY: 615, on: date(15), calendar: calendar) == date(15, 10, 15))
        #expect(grid.time(atY: 99_999, on: date(15), calendar: calendar) == date(15, 23, 45))
    }

    // MARK: Typed times

    @Test(arguments: [
        ("9", 9, 0), ("9:30", 9, 30), ("930", 9, 30), ("9:30pm", 21, 30), ("9pm", 21, 0),
        ("12am", 0, 0), ("12pm", 12, 0), ("21:05", 21, 5), ("0", 0, 0), ("7.15 am", 7, 15),
    ])
    func parsesTypedTimes(text: String, hour: Int, minute: Int) {
        #expect(PlanTimeParser.parse(text, on: date(15), calendar: calendar) == date(15, hour, minute))
    }

    @Test(arguments: ["", "25", "9:7", "13pm", "lunch", "12345", "9:60"])
    func rejectsNonsense(text: String) {
        #expect(PlanTimeParser.parse(text, on: date(15), calendar: calendar) == nil)
    }

    // MARK: "Start a trip?" card

    @Test func suggestsATripOnlyAwayFromHomeWithNoTripToday() {
        let now = date(15)
        let trips = [TripSpan(start: date(1, month: 3), end: date(5, month: 3))]
        #expect(TripSuggestion.shouldSuggest(city: "Melbourne", homeCity: "Sydney", trips: trips, dismissedCities: [], now: now, calendar: calendar))
        #expect(!TripSuggestion.shouldSuggest(city: "Sydney", homeCity: "sydney", trips: trips, dismissedCities: [], now: now, calendar: calendar))
        #expect(!TripSuggestion.shouldSuggest(city: "Melbourne", homeCity: "Sydney", trips: trips, dismissedCities: ["melbourne"], now: now, calendar: calendar))
        #expect(!TripSuggestion.shouldSuggest(city: "Melbourne", homeCity: "Sydney", trips: [TripSpan(start: date(14), end: date(18))], dismissedCities: [], now: now, calendar: calendar))
        #expect(!TripSuggestion.shouldSuggest(city: nil, homeCity: "Sydney", trips: [], dismissedCities: [], now: now, calendar: calendar))
    }
}

/// The words on trip cards.
struct TripTextTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        return calendar
    }()
    private let us = Locale(identifier: "en_US")

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10))!
    }

    @Test func datesReadNaturally() {
        #expect(TripText.dates(TripSpan(start: date(2027, 2, 14), end: date(2027, 2, 18)), calendar: calendar, locale: us) == "Feb 14–18")
        #expect(TripText.dates(TripSpan(start: date(2027, 2, 28), end: date(2027, 3, 3)), calendar: calendar, locale: us) == "Feb 28 – Mar 3")
        #expect(TripText.dates(TripSpan(start: date(2027, 3, 7), end: date(2027, 3, 7)), calendar: calendar, locale: us) == "Mar 7")
        #expect(TripText.dates(TripSpan(start: date(2026, 12, 30), end: date(2027, 1, 2)), calendar: calendar, locale: us)
            == "Dec 30, 2026 – Jan 2, 2027")
    }

    @Test func areaUsesRegionOnlyWhenThereIsOne() {
        #expect(TripText.area(regions: ["Victoria", "Victoria"], countries: ["Australia", "Australia"]) == "Victoria, Australia")
        #expect(TripText.area(regions: ["Victoria", "Tasmania"], countries: ["Australia", "Australia"]) == "Australia")
        #expect(TripText.area(regions: ["Victoria", ""], countries: ["Australia", "New Zealand"]) == "Australia & New Zealand")
        #expect(TripText.area(regions: [], countries: []) == "")
    }

    @Test func dayOfCountsFromOne() {
        let span = TripSpan(start: date(2027, 2, 14), end: date(2027, 2, 18))
        #expect(TripText.dayOf(span, now: date(2027, 2, 15), calendar: calendar) == "Day 2 of 5")
    }
}

/// Typing "14:00 – 16:00" in Add a plan.
struct PlanRangeTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }()

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 16) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour, minute: minute))!
    }

    @Test func parsesRanges() {
        let day = at(0)
        #expect(PlanTimeParser.parseRange("14:00 – 16:00", on: day, calendar: calendar)! == (at(14), at(16)))
        #expect(PlanTimeParser.parseRange("2-4pm", on: day, calendar: calendar)! == (at(14), at(16)))
        #expect(PlanTimeParser.parseRange("9 to 11:30", on: day, calendar: calendar)! == (at(9), at(11, 30)))
        #expect(PlanTimeParser.parseRange("9:30", on: day, calendar: calendar)! == (at(9, 30), at(10, 30)))
        #expect(PlanTimeParser.parseRange("22:00-01:00", on: day, calendar: calendar)! == (at(22), at(0, day: 17)))
        #expect(PlanTimeParser.parseRange("lunch", on: day, calendar: calendar) == nil)
    }
}

/// Memories sort themselves into a trip's legs.
struct TripMemoriesTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }()
    private let melbourne = CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631)
    private let torquay = CLLocationCoordinate2D(latitude: -38.3333, longitude: 144.3167)

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour))!
    }

    private func memory(_ id: String, day: Int, hour: Int = 12, at place: CLLocationCoordinate2D) -> PhotoMemory {
        PhotoMemory(id: id, coordinate: place, takenAt: date(day, hour), kind: .photo)
    }

    @Test func memoriesInsideTheTripGoToTheirLegs() {
        let span = TripSpan(start: date(14), end: date(18))
        let all = [memory("before", day: 12, at: melbourne), memory("tram", day: 15, at: melbourne),
                   memory("coast", day: 17, at: torquay), memory("first", day: 14, hour: 9, at: melbourne)]
        let mine = TripMemories.memories(in: span, from: all, calendar: calendar)
        #expect(mine.map(\.id) == ["first", "tram", "coast"])

        let legs = [TripSorter.Leg(index: 0, span: TripSpan(start: date(14), end: date(15)), coordinate: melbourne),
                    TripSorter.Leg(index: 1, span: TripSpan(start: date(16), end: date(18)), coordinate: torquay)]
        let chapters = TripMemories.chapters(mine, legs: legs, calendar: calendar)
        #expect(chapters.map { $0.memories.map(\.id) } == [["first", "tram"], ["coast"]])
    }

    @Test func noLegsMeansOneChapter() {
        let mine = [memory("a", day: 15, at: melbourne)]
        #expect(TripMemories.chapters(mine, legs: [], calendar: calendar).first?.legIndex == -1)
        #expect(TripMemories.chapters([], legs: [], calendar: calendar).isEmpty)
    }
}

/// Memories sort themselves into a trip's legs.
struct TripMemoriesTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }()
    private let melbourne = CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631)
    private let torquay = CLLocationCoordinate2D(latitude: -38.3333, longitude: 144.3167)

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour))!
    }

    private func memory(_ id: String, day: Int, hour: Int = 12, at place: CLLocationCoordinate2D) -> PhotoMemory {
        PhotoMemory(id: id, coordinate: place, takenAt: date(day, hour), kind: .photo)
    }

    @Test func memoriesInsideTheTripGoToTheirLegs() {
        let span = TripSpan(start: date(14), end: date(18))
        let all = [memory("before", day: 12, at: melbourne), memory("tram", day: 15, at: melbourne),
                   memory("coast", day: 17, at: torquay), memory("first", day: 14, hour: 9, at: melbourne)]
        let mine = TripMemories.memories(in: span, from: all, calendar: calendar)
        #expect(mine.map(\.id) == ["first", "tram", "coast"])

        let legs = [TripSorter.Leg(index: 0, span: TripSpan(start: date(14), end: date(15)), coordinate: melbourne),
                    TripSorter.Leg(index: 1, span: TripSpan(start: date(16), end: date(18)), coordinate: torquay)]
        let chapters = TripMemories.chapters(mine, legs: legs, calendar: calendar)
        #expect(chapters.map { $0.memories.map(\.id) } == [["first", "tram"], ["coast"]])
    }

    @Test func noLegsMeansOneChapter() {
        let mine = [memory("a", day: 15, at: melbourne)]
        #expect(TripMemories.chapters(mine, legs: [], calendar: calendar).first?.legIndex == -1)
        #expect(TripMemories.chapters([], legs: [], calendar: calendar).isEmpty)
    }
}

/// The recap's app-written words.
struct RecapTextTests {
    @Test func headlineGoesFromFirstToLastLeg() {
        #expect(RecapText.headline(tripName: "Melbourne & GOR", legNames: ["Melbourne", "Great Ocean Road"]) == "From Melbourne to Great Ocean Road")
        #expect(RecapText.headline(tripName: "Hobart weekend", legNames: ["Hobart"]) == "Hobart weekend")
        #expect(RecapText.headline(tripName: "", legNames: []) == "A trip worth keeping")
    }

    @Test func introCountsWhatYouHave() {
        #expect(RecapText.intro(days: 5, legs: 2, memories: 12, isFinished: false) == "5 days, 2 legs and 12 memories so far.")
        #expect(RecapText.intro(days: 1, legs: 0, memories: 1, isFinished: true) == "1 day and 1 memory.")
    }
}
