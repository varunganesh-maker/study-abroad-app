import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import StudyAbroad

/// Drafting a scrapbook from a time period, and scrapbooks in the backup file.
@MainActor
struct ScrapbookTests {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Sydney")!
        return calendar
    }()
    private let sydney = CLLocationCoordinate2D(latitude: -33.8568, longitude: 151.2153)
    private let noteKey = "note-6F9619FF-8B86-D011-B42D-00C04FC964FF"

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour, minute: minute))!
    }

    private func photo(_ id: String, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, kind: PhotoMemory.Kind = .photo) -> PhotoMemory {
        PhotoMemory(id: id, coordinate: sydney, takenAt: date(day, hour, minute), kind: kind)
    }

    private func draft(_ memories: [PhotoMemory], from: Int = 14, to: Int = 18,
                       starred: Set<String> = [], captioned: Set<String> = []) -> [ScrapbookDrafter.Page] {
        ScrapbookDrafter.draft(period: TripSpan(start: date(from), end: date(to)), memories: memories,
                               starred: starred, captioned: captioned, calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    // MARK: Drafting

    @Test func blankScrapbookIsJustAnEmptyCover() {
        let pages = ScrapbookDrafter.draft(period: nil, memories: [photo("a", 15)])
        #expect(pages == [ScrapbookDrafter.Page(template: .cover, title: "", keys: [])])
    }

    @Test func emptyPeriodStillHasACover() {
        let pages = draft([photo("outside", 20)])
        #expect(pages.count == 1)
        #expect(pages[0].template == .cover)
        #expect(pages[0].keys.isEmpty)
    }

    @Test func memoriesOutsideThePeriodOrWithNoDateAreLeftOut() {
        let undated = PhotoMemory(id: "undated", coordinate: sydney, takenAt: nil, kind: .photo)
        let pages = draft([photo("before", 13, 23, 59), photo("in", 15), photo("after", 19, 0, 1), undated])
        let keys = pages.dropFirst().flatMap(\.keys)
        #expect(keys == ["in"])
    }

    @Test func coverPrefersAStarredPhotoThenACaptionedOne() {
        let memories = [photo("first", 15, 9), photo("captioned", 15, 10), photo("starred", 16, 9), photo("video", 14, 8, kind: .video)]
        #expect(draft(memories, starred: ["starred"], captioned: ["captioned"])[0].keys == ["starred"])
        #expect(draft(memories, captioned: ["captioned"])[0].keys == ["captioned"])
        #expect(draft(memories)[0].keys == ["first"])
        #expect(draft([photo("video", 14, 8, kind: .video), photo(noteKey, 14, 9, kind: .text)])[0].keys == ["video"])
    }

    @Test func eachDayGetsItsOwnPagesWithTheDayAsHeading() {
        let pages = draft([photo("a", 15, 9), photo("b", 15, 10), photo("c", 16, 9)])
        #expect(pages.map(\.template) == [.cover, .polaroids, .feature])
        #expect(pages[1].keys == ["a", "b"])
        #expect(pages[1].title == "Mon, Feb 15")
        #expect(pages[2].title == "Tue, Feb 16")
    }

    @Test func daysFollowTheCalendarTimeZone() {
        // 11:30 PM and 12:30 AM in Sydney are different days even if they're the same day at home.
        let pages = draft([photo("late", 15, 23, 30), photo("early", 16, 0, 30)])
        #expect(pages.dropFirst().map(\.keys) == [["late"], ["early"]])
    }

    @Test func notesGetJournalPagesAndPhotosGoFourToAPage() {
        let morning = (0..<5).map { photo("p\($0)", 15, 9, $0) }
        let pages = draft(Array(morning.prefix(4)) + [photo(noteKey, 15, 10, kind: .text), photo("p5", 15, 11)])
        #expect(pages.dropFirst().map(\.template) == [.polaroids, .journal, .feature])
        #expect(pages[1].keys == ["p0", "p1", "p2", "p3"])
        #expect(pages[2].keys == [noteKey])
        // Five photos in a row: four on a Polaroids page, the fifth gets a Feature page.
        #expect(ScrapbookDrafter.pagesForDay(morning, title: "").map(\.template) == [.polaroids, .feature])
    }

    @Test func busyDayIsCappedAndKeepsStarredCaptionedNotesAndVideos() {
        let day = (0..<30).map { photo("p\($0)", 15, 8, $0) }
            + [photo("video", 15, 9, 10, kind: .video), photo(noteKey, 15, 9, 20, kind: .text)]
        let pages = draft(day, starred: ["p29"], captioned: ["p3"])
        let keys = pages.dropFirst().flatMap(\.keys)
        #expect(keys.count == ScrapbookDrafter.perDay)
        for wanted in ["p29", "p3", "video", noteKey] { #expect(keys.contains(wanted)) }
        // Still in time order.
        let order = day.map(\.id)
        #expect(keys == keys.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! })
    }

    @Test func spreadIsEvenAndTheSameEveryTime() {
        let day = (0..<12).map { photo("p\($0)", 15, 8, $0) }
        let picked = ScrapbookDrafter.pick(day, limit: 3, starred: [], captioned: []).map(\.id)
        #expect(picked == ["p2", "p6", "p10"])
        #expect(ScrapbookDrafter.pick(day, limit: 3, starred: [], captioned: []).map(\.id) == picked)
        #expect(ScrapbookDrafter.pick(Array(day.prefix(2)), limit: 3, starred: [], captioned: []).count == 2)
    }

    @Test func longPeriodNeverGoesOverTheCap() {
        // 100 days, 10 photos a day.
        let start = date(1)
        let memories = (0..<1000).map { index in
            PhotoMemory(id: "p\(index)", coordinate: sydney,
                        takenAt: start.addingTimeInterval(Double(index / 10) * 86_400 + Double(index % 10) * 600), kind: .photo)
        }
        let pages = ScrapbookDrafter.draft(period: TripSpan(start: start, end: start.addingTimeInterval(99 * 86_400)),
                                           memories: memories, calendar: calendar)
        #expect(pages.dropFirst().flatMap(\.keys).count == 100 * ScrapbookDrafter.perDay)
        #expect(pages.allSatisfy { $0.keys.count <= 4 })
    }

    @Test func pageKeysDropBlankAndMultiLineKeys() {
        let page = ScrapbookPage(scrapbookID: UUID(), order: 0, template: .polaroids)
        page.memoryKeys = ["a", "", "b\nc", "d"]
        #expect(page.memoryKeys == ["a", "d"])
        page.templateRaw = "sticker-wall"
        #expect(page.template == .polaroids)
    }

    // MARK: Saving and the backup file

    private final class Containers { var all: [ModelContainer] = [] }
    private let containers = Containers()

    private func freshContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: MemoryEntry.self, Visit.self, WantToGoPlace.self, Trip.self, TripLeg.self, ItineraryItem.self,
            TripHighlight.self, TripDayNote.self, Scrapbook.self, ScrapbookPage.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        containers.all.append(container)
        return ModelContext(container)
    }

    @Test func makerSavesTheDraftAndDeleteTakesThePagesToo() throws {
        let context = try freshContext()
        let book = ScrapbookMaker.create(title: "Week one", period: TripSpan(start: date(14), end: date(18)),
                                         memories: [photo("a", 15), photo("b", 16)], into: context)
        #expect(try context.fetch(FetchDescriptor<ScrapbookPage>()).count == 3)
        ScrapbookMaker.delete(book, context: context)
        #expect(try context.fetch(FetchDescriptor<Scrapbook>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<ScrapbookPage>()).isEmpty)
    }

    @Test func scrapbooksSurviveABackupOnce() throws {
        let phone = try freshContext()
        let tripID = UUID()
        let book = ScrapbookMaker.create(title: "Melbourne", period: TripSpan(start: date(14), end: date(18)), tripID: tripID,
                                         memories: [photo("a", 15), photo(noteKey, 15, 13, kind: .text)], into: phone)
        let page = try phone.fetch(FetchDescriptor<ScrapbookPage>()).first { $0.template == .journal }!
        page.text = "The city woke up slowly today."
        try phone.save()

        let file = try BackupFile.decode(Backup.make(context: phone).encoded())
        let fresh = try freshContext()
        _ = Backup.restore(file, into: fresh)
        _ = Backup.restore(file, into: fresh)

        let books = try fresh.fetch(FetchDescriptor<Scrapbook>())
        #expect(books.count == 1)
        #expect(books.first?.id == book.id)
        #expect(books.first?.tripID == tripID.uuidString)
        #expect(books.first?.period != nil)
        let pages = try fresh.fetch(FetchDescriptor<ScrapbookPage>(sortBy: [SortDescriptor(\.order)]))
        #expect(pages.map(\.template) == [.cover, .feature, .journal])
        #expect(pages.last?.memoryKeys == [noteKey])
        #expect(pages.last?.text == "The city woke up slowly today.")
    }

    @Test func restoreChecksPageKeys() {
        let bad = "note-../../Documents/secret"
        let keys = Backup.restoredKeys(["here", "old-id", "gone", bad, noteKey, ""],
                                       localIDs: ["old-id": "new-id"],
                                       assetExists: { ["here", "new-id"].contains($0) })
        #expect(keys == ["here", "new-id", noteKey])
    }

    @Test func restoreFixesEditedFields() throws {
        var file = BackupFile()
        file.scrapbooks = [BackupFile.ScrapbookRecord(
            id: UUID(), title: "Edited", hasPeriod: true, startDate: date(18), endDate: date(14), tripID: "not-a-uuid",
            createdAt: date(1),
            pages: [.init(id: UUID(), order: 7, template: "mystery", title: "", text: "", keys: [])]
        )]
        let context = try freshContext()
        _ = Backup.restore(file, into: context)
        let book = try #require(try context.fetch(FetchDescriptor<Scrapbook>()).first)
        #expect(book.endDate >= book.startDate)
        #expect(book.tripID == "")
        let page = try #require(try context.fetch(FetchDescriptor<ScrapbookPage>()).first)
        #expect(page.template == .polaroids)
        #expect(page.order == 0)
    }

    @Test func backupsFromBeforeScrapbooksStillOpen() throws {
        let json = #"{"version":1,"exportedAt":0,"memories":[],"visits":[]}"#
        let file = try BackupFile.decode(Data(json.utf8))
        #expect(file.scrapbooks == nil)
    }
}
