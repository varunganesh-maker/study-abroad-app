import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import StudyAbroad

/// Scrapbook pages: layouts, autofill, move / swap / replace / remove, changing a page's layout,
/// matched notes, saving, and scrapbooks in the backup file.
@MainActor
struct ScrapbookTests {
    private let melbourne = CLLocationCoordinate2D(latitude: -37.8183, longitude: 144.9671)
    private let torquay = CLLocationCoordinate2D(latitude: -38.3333, longitude: 144.3167)
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Australia/Melbourne")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 2, day: day, hour: hour))!
    }

    private func keys(_ pages: [[PageSlot]]) -> [[String]] { pages.map { $0.map(\.key) } }

    // MARK: Layouts

    @Test func presetsHaveTheSlotCountsInTheFigma() {
        #expect(PageLayout.presets.map { PageLayout.slotCount($0) } == [1, 2, 4, 1, 3])
        for layout in PageLayout.presets {
            for frame in PageLayout.frames(layout) {
                #expect(frame.x >= 0 && frame.y >= 0 && frame.x + frame.width <= 1.0001 && frame.y + frame.height <= 1.0001)
            }
        }
    }

    @Test func makeYourOwnStartsWithOneToSixSlotsInsideThePage() {
        for count in 1...6 {
            let frames = PageLayout.customStart(count: count)
            #expect(frames.count == count)
            #expect(frames.allSatisfy { $0 == $0.clamped })
        }
        #expect(PageLayout.customStart(count: 9).count == 6)
        #expect(PageLayout.customStart(count: 0).count == 1)
        // A custom layout with no frames falls back to one big photo.
        #expect(PageLayout.slotCount(.custom, custom: []) == 1)
    }

    @Test func slotFramesAreKeptOnThePage() {
        let wild = SlotFrame(x: 0.9, y: -2, width: 3, height: 0.01, tilt: 40).clamped
        #expect(wild.width == 1 && wild.x == 0)
        #expect(wild.height == 0.15 && wild.y == 0)
        #expect(wild.tilt == 8)
        let nan = SlotFrame(x: .nan, y: .infinity, width: .nan, height: 0.5).clamped
        #expect(nan.x.isFinite && nan.y.isFinite && nan.width.isFinite)
    }

    // MARK: Filling

    @Test func autofillKeepsPickingOrderAndFillsPageByPage() {
        let pages = ScrapbookEditor.autofill(["a", "b", "c", "d", "e"], capacity: 2)
        #expect(keys(pages) == [["a", "b"], ["c", "d"], ["e", ""]])
        #expect(keys(ScrapbookEditor.autofill([], capacity: 4)) == [["", "", "", ""]])
    }

    @Test func fillMyselfMakesEnoughEmptyPages() {
        #expect(ScrapbookEditor.emptyPages(itemCount: 6, capacity: 4).count == 2)
        #expect(ScrapbookEditor.emptyPages(itemCount: 0, capacity: 3).count == 1)
        #expect(ScrapbookEditor.emptyPages(itemCount: 3, capacity: 1).allSatisfy { $0 == [PageSlot()] })
    }

    @Test func trayShowsPickedItemsNotOnAPage() {
        let pages = [[PageSlot(key: "b"), PageSlot()]]
        #expect(ScrapbookEditor.unplaced(picked: ["a", "b", "c"], pages: pages) == ["a", "c"])
    }

    @Test func fillingAPageUsesEmptySpotsAndReturnsTheRest() {
        var slots = [PageSlot(key: "a"), PageSlot(), PageSlot()]
        let rest = ScrapbookEditor.fill(&slots, with: ["b", "c", "d"])
        #expect(slots.map(\.key) == ["a", "b", "c"])
        #expect(rest == ["d"])
    }

    // MARK: Edit photo

    @Test func swapTradesPhotosAndEachKeepsItsNote() {
        var pages = [[PageSlot(key: "a", note: "salt in the air")], [PageSlot(key: "b", note: "first tram"), PageSlot()]]
        ScrapbookEditor.swap(.init(page: 0, slot: 0), .init(page: 1, slot: 0), in: &pages)
        #expect(pages[0][0] == PageSlot(key: "b", note: "first tram"))
        #expect(pages[1][0] == PageSlot(key: "a", note: "salt in the air"))
        // Out of range does nothing.
        let before = pages
        ScrapbookEditor.swap(.init(page: 0, slot: 0), .init(page: 5, slot: 0), in: &pages)
        #expect(pages == before)
    }

    @Test func moveOnlyGoesToAnEmptySpot() {
        var pages = [[PageSlot(key: "a", note: "n")], [PageSlot(key: "b"), PageSlot()]]
        #expect(!ScrapbookEditor.move(from: .init(page: 0, slot: 0), to: .init(page: 1, slot: 0), in: &pages))
        #expect(ScrapbookEditor.move(from: .init(page: 0, slot: 0), to: .init(page: 1, slot: 1), in: &pages))
        #expect(keys(pages) == [[""], ["b", "a"]])
        #expect(pages[1][1].note == "n")
    }

    @Test func replaceKeepsTheSpotAndDropsTheOldNote() {
        var pages = [[PageSlot(key: "a", note: "about a")]]
        ScrapbookEditor.replace(.init(page: 0, slot: 0), with: "z", in: &pages)
        #expect(pages[0][0] == PageSlot(key: "z"))
        ScrapbookEditor.replace(.init(page: 0, slot: 0), with: "bad\nkey", in: &pages)
        #expect(pages[0][0].key == "z")
    }

    @Test func removeLeavesAnEmptySpot() {
        var pages = [[PageSlot(key: "a", note: "x"), PageSlot(key: "b")]]
        ScrapbookEditor.remove(.init(page: 0, slot: 0), in: &pages)
        #expect(keys(pages) == [["", "b"]])
    }

    // MARK: Change layout

    @Test func smallerLayoutKeepsOrderAndSendsTheRestToTheTray() {
        let slots = [PageSlot(key: "a", note: "1"), PageSlot(), PageSlot(key: "b"), PageSlot(key: "c")]
        let result = ScrapbookEditor.relayout(slots, count: 2)
        #expect(result.slots == [PageSlot(key: "a", note: "1"), PageSlot(key: "b")])
        #expect(result.overflow == ["c"])
        let bigger = ScrapbookEditor.relayout(slots, count: 5)
        #expect(bigger.slots.map(\.key) == ["a", "b", "c", "", ""])
        #expect(bigger.overflow.isEmpty)
    }

    // MARK: Stored slots

    @Test func pageSlotsSurviveTheirJSONAndDropBadKeys() {
        let page = ScrapbookPage(scrapbookID: UUID(), order: 0, layout: .sideBySide,
                                 slots: [PageSlot(key: "a", note: "hi"), PageSlot(key: "x\ny"), PageSlot(key: "extra")])
        #expect(page.slots == [PageSlot(key: "a", note: "hi"), PageSlot()])
        page.slotsJSON = "not json"
        #expect(page.slots == [PageSlot(), PageSlot()])
        page.layoutRaw = "sticker-wall"
        #expect(page.layout == .oneBig)
        #expect(page.slots.count == 1)
    }

    @Test func pickedKeysAreCleanedAndUnique() {
        let book = Scrapbook(title: "T", period: nil)
        book.pickedKeys = ["a", "", "b", "a", "c\nd"]
        #expect(book.pickedKeys == ["a", "b"])
    }

    // MARK: Matched notes

    @Test func notesMatchByDayAndPlace() {
        let photo = PhotoMemory(id: "p", coordinate: melbourne, takenAt: date(15, 19), kind: .photo)
        let nearNote = PhotoMemory(id: "note-1", coordinate: melbourne, takenAt: date(15, 20), kind: .text)
        let farNote = PhotoMemory(id: "note-2", coordinate: torquay, takenAt: date(15, 20), kind: .text)
        let otherDay = PhotoMemory(id: "note-3", coordinate: melbourne, takenAt: date(16, 9), kind: .text)
        let place = NoteMatcher.Place(name: "Flinders Street", coordinate: melbourne, arrival: date(15, 18),
                                      recap: "The last tram caught all the light.")
        let found = NoteMatcher.suggestions(
            for: photo, caption: "Blue hour, Flinders\nPinned to Flinders Street.",
            notes: [(nearNote, "Waited for the lights"), (farNote, "Surf"), (otherDay, "Brunch")],
            places: [place], calendar: calendar, locale: Locale(identifier: "en_US"))
        #expect(found.map(\.id) == ["caption", "place-\(place.arrival.timeIntervalSince1970)", "note-1"])
        #expect(found[0].title == "Blue hour, Flinders")
        #expect(found[0].body == "Pinned to Flinders Street.")
        #expect(found[1].label == "Flinders Street · Feb 15")
        #expect(found[1].text == "Flinders Street\nThe last tram caught all the light.")
    }

    @Test func undatedPhotoOnlyOffersItsCaption() {
        let photo = PhotoMemory(id: "p", coordinate: melbourne, takenAt: nil, kind: .photo)
        #expect(NoteMatcher.suggestions(for: photo, caption: "", notes: [], places: []).isEmpty)
        #expect(NoteMatcher.suggestions(for: photo, caption: "Hi", notes: [], places: []).map(\.text) == ["Hi"])
    }

    // MARK: Saving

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

    private func pages(_ context: ModelContext) throws -> [ScrapbookPage] {
        try context.fetch(FetchDescriptor<ScrapbookPage>(sortBy: [SortDescriptor(\.order)]))
    }

    @Test func makerAutofillsOrLeavesEmptySpots() throws {
        let context = try freshContext()
        ScrapbookMaker.create(title: "A", period: nil, picked: ["a", "b", "c"], layout: .sideBySide, autofill: true, into: context)
        #expect(try pages(context).map { $0.slots.map(\.key) } == [["a", "b"], ["c", ""]])
        let manual = try freshContext()
        let book = ScrapbookMaker.create(title: "B", period: nil, picked: ["a", "b", "c"], layout: .collage, autofill: false, into: manual)
        #expect(try pages(manual).map(\.keys) == [[]])
        #expect(book.pickedKeys == ["a", "b", "c"])
    }

    @Test func customLayoutIsUsedForEveryPage() throws {
        let context = try freshContext()
        let frames = PageLayout.customStart(count: 5)
        ScrapbookMaker.create(title: "C", period: nil, picked: (1...7).map { "k\($0)" }, layout: .custom,
                              customFrames: frames, autofill: true, into: context)
        let saved = try pages(context)
        #expect(saved.count == 2)
        #expect(saved.allSatisfy { $0.layout == .custom && $0.customFrames == frames })
    }

    @Test func addingPhotosFillsThePageThenAddsPagesAfterIt() throws {
        let context = try freshContext()
        let book = ScrapbookMaker.create(title: "D", period: nil, picked: ["a", "b", "c"], layout: .sideBySide, autofill: true, into: context)
        var all = try pages(context)
        let added = ScrapbookMaker.add(["x", "y", "z"], to: all[0], in: book, pages: all, context: context)
        // Page 1 is full, so x and y get a new page right after it, and z another.
        #expect(added == 2)
        all = try pages(context)
        #expect(all.map { $0.slots.map(\.key) } == [["a", "b"], ["x", "y"], ["z", ""], ["c", ""]])
        #expect(book.pickedKeys == ["a", "b", "c", "x", "y", "z"])
    }

    @Test func changingLayoutPutsExtraPhotosBackInTheTray() throws {
        let context = try freshContext()
        let book = ScrapbookMaker.create(title: "E", period: nil, picked: ["a", "b", "c", "d"], layout: .fourPolaroids, autofill: true, into: context)
        let page = try #require(try pages(context).first)
        ScrapbookMaker.setLayout(.oneBig, on: page, in: book, context: context)
        #expect(page.keys == ["a"])
        #expect(ScrapbookEditor.unplaced(picked: book.pickedKeys, pages: [page.slots]) == ["b", "c", "d"])
    }

    @Test func notesOnPhotosPushedToTheTrayWaitWithThem() throws {
        let context = try freshContext()
        let book = ScrapbookMaker.create(title: "N", period: nil, picked: ["a", "b"], layout: .sideBySide, autofill: true, into: context)
        let page = try #require(try pages(context).first)
        var slots = page.slots
        slots[1].note = "Sunset at the pier"
        page.slots = slots
        ScrapbookMaker.setLayout(.oneBig, on: page, in: book, context: context)
        #expect(page.keys == ["a"])
        #expect(book.trayNotes == ["b": "Sunset at the pier"])
        book.trayNotes = [:]
        #expect(book.trayNotesJSON == "")
    }

    @Test func deletingAPageRenumbersAndDeletingABookTakesItsPages() throws {
        let context = try freshContext()
        let book = ScrapbookMaker.create(title: "F", period: nil, picked: ["a", "b", "c"], layout: .oneBig, autofill: true, into: context)
        let all = try pages(context)
        ScrapbookMaker.delete(all[1], from: all, context: context)
        #expect(try pages(context).map(\.order) == [0, 1])
        ScrapbookMaker.delete(book, context: context)
        #expect(try context.fetch(FetchDescriptor<Scrapbook>()).isEmpty)
        #expect(try pages(context).isEmpty)
    }

    // MARK: Backup

    @Test func scrapbooksSurviveABackupOnce() throws {
        let phone = try freshContext()
        let tripID = UUID()
        let book = ScrapbookMaker.create(title: "Great Ocean Road", subtitle: "Melbourne & the coast",
                                         period: TripSpan(start: date(14), end: date(18)), tripID: tripID,
                                         picked: ["a", "b", "c"], layout: .custom, customFrames: PageLayout.customStart(count: 2),
                                         autofill: true, into: phone)
        let first = try #require(try pages(phone).first)
        first.title = "The long way round"
        first.note = "took the scenic route"
        first.isStarred = true
        var slots = first.slots
        slots[0].note = "salt in the air"
        first.slots = slots
        first.extras = [PageExtra(kind: .map, latitude: -38.68, longitude: 143.39, title: "Apollo Bay"),
                        PageExtra(kind: .song, link: "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC", title: "Drive")]
        try phone.save()

        let file = try BackupFile.decode(Backup.make(context: phone).encoded())
        let fresh = try freshContext()
        _ = Backup.restore(file, into: fresh)
        _ = Backup.restore(file, into: fresh)

        let books = try fresh.fetch(FetchDescriptor<Scrapbook>())
        #expect(books.count == 1)
        let restored = try #require(books.first)
        #expect(restored.id == book.id)
        #expect(restored.tripID == tripID.uuidString)
        #expect(restored.subtitle == "Melbourne & the coast")
        #expect(restored.baseLayout == .custom)
        #expect(restored.baseCustomFrames.count == 2)
        #expect(restored.pickedKeys == ["a", "b", "c"])
        let restoredPages = try pages(fresh)
        #expect(restoredPages.map { $0.slots.map(\.key) } == [["a", "b"], ["c", ""]])
        #expect(restoredPages[0].title == "The long way round")
        #expect(restoredPages[0].note == "took the scenic route")
        #expect(restoredPages[0].isStarred)
        #expect(restoredPages[0].slots[0].note == "salt in the air")
        #expect(restoredPages[0].extras.map(\.title) == ["Apollo Bay", "Drive"])
        #expect(restoredPages[1].extras.isEmpty)
    }

    @Test func restoreChecksKeys() {
        let keys = Backup.restoredKeys(["here", "old-id", "gone", "note-6F9619FF-8B86-D011-B42D-00C04FC964FF", "", "a\nb"],
                                       localIDs: ["old-id": "new-id"],
                                       assetExists: { ["here", "new-id", "a\nb"].contains($0) })
        #expect(keys == ["here", "new-id"])
    }

    @Test func restoreFixesEditedFields() throws {
        var file = BackupFile()
        file.scrapbooks = [BackupFile.ScrapbookRecord(
            id: UUID(), title: "Edited", subtitle: "", hasPeriod: true, startDate: date(18), endDate: date(14),
            tripID: "not-a-uuid", createdAt: date(1), isFavorite: false, baseLayout: "mystery", baseCustomFrames: [],
            picked: [],
            pages: [.init(id: UUID(), order: 7, title: "", layout: "custom",
                          customFrames: Array(repeating: SlotFrame(x: 5, y: 5, width: 9, height: 9), count: 9),
                          slots: [PageSlot(key: "x")], note: "", isStarred: false)]
        )]
        let context = try freshContext()
        _ = Backup.restore(file, into: context)
        let book = try #require(try context.fetch(FetchDescriptor<Scrapbook>()).first)
        #expect(book.endDate >= book.startDate)
        #expect(book.tripID == "")
        #expect(book.baseLayout == .oneBig)
        let page = try #require(try pages(context).first)
        #expect(page.order == 0)
        #expect(page.customFrames.count == 6)
        #expect(page.customFrames.allSatisfy { $0 == $0.clamped })
        #expect(page.slots.first?.key == "x")
    }

    @Test func backupsFromBeforeScrapbooksStillOpen() throws {
        let json = #"{"version":1,"exportedAt":0,"memories":[],"visits":[]}"#
        let file = try BackupFile.decode(Data(json.utf8))
        #expect(file.scrapbooks == nil)
    }
}
