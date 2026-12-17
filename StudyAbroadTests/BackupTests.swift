import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import StudyAbroad

/// Backing up and restoring captions, notes and ratings, using throwaway in-memory databases.
@MainActor
struct BackupTests {
    private let sydney = CLLocationCoordinate2D(latitude: -33.8568, longitude: 151.2153)
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)
    private let noteKey = "note-6F9619FF-8B86-D011-B42D-00C04FC964FF"
    /// Keeps the in-memory databases alive for the whole test.
    private let containers = Containers()

    private final class Containers {
        var all: [ModelContainer] = []
    }

    private func freshContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: MemoryEntry.self, Visit.self, WantToGoPlace.self, Trip.self, TripLeg.self, ItineraryItem.self, TripHighlight.self, TripDayNote.self,
            Scrapbook.self, ScrapbookPage.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        containers.all.append(container)
        return ModelContext(container)
    }

    /// A phone with one captioned photo, one text note and one rated place.
    private func filledContext() throws -> ModelContext {
        let context = try freshContext()
        let library = MemoryLibrary(context: context)
        library.addAsset("photo-1", kind: .photo, source: .picker, coordinate: nil)
        library.setCaption("Bondi at dusk", for: "photo-1")
        library.addNote(kind: .text, text: "Barista remembered me", coordinate: sydney, takenAt: noon, key: noteKey)
        let visit = Visit(coordinate: sydney, arrival: noon, departure: noon.addingTimeInterval(3600))
        visit.placeName = "AP Bakery"
        visit.rating = 9.2
        visit.recap = "Flaky pastry"
        visit.status = .saved
        context.insert(visit)
        try context.save()
        return context
    }

    @Test func roundTripsThroughJSON() throws {
        let file = Backup.make(context: try filledContext(), rule: AutoAddRule(mode: .from, start: noon))

        let decoded = try BackupFile.decode(try file.encoded())

        #expect(decoded == file)
        #expect(decoded.memories.count == 2)
        #expect(decoded.visits.count == 1)
        #expect(decoded.autoAddMode == "from")
    }

    @Test func restoresEverythingOntoAnEmptyPhone() throws {
        let file = Backup.make(context: try filledContext())
        let empty = try freshContext()

        let result = Backup.restore(file, into: empty)
        let library = MemoryLibrary(context: empty)

        #expect(result.memoriesAdded == 2)
        #expect(result.visitsAdded == 1)
        #expect(library.captions["photo-1"] == "Bondi at dusk")
        #expect(library.captions[noteKey] == "Barista remembered me")
        let visits = try empty.fetch(FetchDescriptor<Visit>())
        #expect(visits.first?.rating == 9.2)
        #expect(visits.first?.status == .saved)
    }

    @Test func restoringTwiceAddsNothingTheSecondTime() throws {
        let file = Backup.make(context: try filledContext())
        let phone = try freshContext()

        _ = Backup.restore(file, into: phone)
        let second = Backup.restore(file, into: phone)

        #expect(second == Backup.RestoreResult())
        #expect(try phone.fetch(FetchDescriptor<MemoryEntry>()).count == 2)
        #expect(try phone.fetch(FetchDescriptor<Visit>()).count == 1)
    }

    @Test func neverOverwritesACaptionYouChangedSince() throws {
        let file = Backup.make(context: try filledContext())
        let phone = try freshContext()
        let library = MemoryLibrary(context: phone)
        library.addAsset("photo-1", kind: .photo, source: .picker, coordinate: nil)
        library.setCaption("Newer caption", for: "photo-1")

        _ = Backup.restore(file, into: phone)
        library.reload()

        #expect(library.captions["photo-1"] == "Newer caption")
    }

    @Test func fillsInAnEmptyCaption() throws {
        let file = Backup.make(context: try filledContext())
        let phone = try freshContext()
        let library = MemoryLibrary(context: phone)
        library.addAsset("photo-1", kind: .photo, source: .autoAdd, coordinate: nil)

        let result = Backup.restore(file, into: phone)
        library.reload()

        #expect(result.captionsFilled == 1)
        #expect(library.captions["photo-1"] == "Bondi at dusk")
    }

    @Test func photosNotOnThisPhoneAreCountedButNotesStillComeBack() throws {
        let file = Backup.make(context: try filledContext())
        let phone = try freshContext()

        let result = Backup.restore(file, into: phone, assetExists: { _ in false })

        #expect(result.notFound == 1)
        #expect(result.memoriesAdded == 1) // the note
        #expect(MemoryLibrary(context: phone).contains(noteKey))
    }

    @Test func newPhoneIdsAreUsedWhenPhotosKnowsThem() throws {
        let file = Backup.make(context: try filledContext())
        let phone = try freshContext()

        let result = Backup.restore(file, into: phone, localIDs: ["photo-1": "new-phone-id"],
                                    assetExists: { $0 == "new-phone-id" })

        #expect(result.notFound == 0)
        #expect(MemoryLibrary(context: phone).captions["new-phone-id"] == "Bondi at dusk")
    }

    @Test func ignoresNoteNamesThatCouldEscapeTheVoiceNotesFolder() throws {
        var file = BackupFile()
        file.memories = [BackupFile.Memory(
            key: "../../default.store", kind: "voice", source: "note", caption: "", isHidden: false,
            latitude: sydney.latitude, longitude: sydney.longitude, takenAt: noon, addedAt: noon, duration: 1,
            cloudID: nil, audio: Data("not audio".utf8)
        )]
        let phone = try freshContext()

        let result = Backup.restore(file, into: phone)

        #expect(result.memoriesAdded == 0)
        #expect(Backup.isValidNoteKey(noteKey))
        #expect(!Backup.isValidNoteKey("note-../../x"))
    }

    @Test func wantToGoListAndPlaceKindsSurviveABackup() throws {
        let phone = try freshContext()
        let visit = Visit(coordinate: sydney, arrival: noon, departure: noon.addingTimeInterval(3_600))
        visit.placeName = "AP Bakery"
        visit.rating = 9.2
        visit.statusRaw = Visit.Status.saved.rawValue
        visit.categoryRaw = "MKPOICategoryBakery"
        phone.insert(visit)
        phone.insert(WantToGoPlace(name: "Patricia Coffee Brewers", category: "MKPOICategoryCafe",
                                   coordinate: CLLocationCoordinate2D(latitude: -37.8136, longitude: 144.9631),
                                   city: "Melbourne"))
        try phone.save()

        let file = try BackupFile.decode(try Backup.make(context: phone).encoded())
        let newPhone = try freshContext()
        _ = Backup.restore(file, into: newPhone)
        _ = Backup.restore(file, into: newPhone) // twice: no duplicates

        let saved = try newPhone.fetch(FetchDescriptor<WantToGoPlace>())
        #expect(saved.map(\.name) == ["Patricia Coffee Brewers"])
        #expect(saved.first?.city == "Melbourne")
        let visits = try newPhone.fetch(FetchDescriptor<Visit>())
        #expect(visits.map(\.categoryRaw) == ["MKPOICategoryBakery"])
    }

    @Test func backupsFromBeforeRecommendationsStillOpen() throws {
        // A backup written before "For you": no want-to-go list, no place kinds.
        let old = """
        {"version":1,"exportedAt":0,"memories":[],"visits":[{"latitude":-33.8568,"longitude":151.2153,\
        "arrival":0,"departure":3600,"placeName":"AP Bakery","rating":9,"recap":"","status":"saved"}]}
        """
        let file = try BackupFile.decode(Data(old.utf8))
        #expect(file.wantToGo == nil)
        #expect(file.visits.first?.category == nil)
        let phone = try freshContext()
        let result = Backup.restore(file, into: phone)
        #expect(result.visitsAdded == 1)
    }

    @Test func rejectsAFileThatIsNotABackup() {
        #expect(throws: (any Error).self) {
            try BackupFile.decode(Data("{\"hello\": 1}".utf8))
        }
    }

    @Test func tripsWithLegsPlansAndStarsSurviveABackup() throws {
        let phone = try freshContext()
        let trip = Trip(name: "Melbourne & Great Ocean Road", startDate: noon, endDate: noon.addingTimeInterval(4 * 86_400))
        trip.companions = ["Sam", "Priya"]
        trip.coverStyle = .photo
        phone.insert(trip)
        phone.insert(TripLeg(tripID: trip.id, order: 0, name: "Melbourne", coordinate: sydney,
                             startDate: noon, endDate: noon.addingTimeInterval(86_400)))
        let plan = ItineraryItem(tripID: trip.id, start: noon, end: noon.addingTimeInterval(3600), title: "Brunch")
        plan.photoKeys = ["photo-1", "photo-2"]
        phone.insert(plan)
        phone.insert(TripHighlight(tripID: trip.id, kind: .event, key: plan.id.uuidString))
        phone.insert(TripDayNote(tripID: trip.id, dayKey: "2027-02-15", text: "The city woke up slowly today."))
        try phone.save()

        let file = try BackupFile.decode(try Backup.make(context: phone).encoded())
        let fresh = try freshContext()
        _ = Backup.restore(file, into: fresh)
        _ = Backup.restore(file, into: fresh) // restoring twice doesn't duplicate

        let trips = try fresh.fetch(FetchDescriptor<Trip>())
        #expect(trips.count == 1)
        #expect(trips.first?.companions == ["Sam", "Priya"])
        #expect(trips.first?.coverStyle == .photo)
        #expect(try fresh.fetch(FetchDescriptor<TripLeg>()).map(\.name) == ["Melbourne"])
        #expect(try fresh.fetch(FetchDescriptor<ItineraryItem>()).first?.photoKeys == ["photo-1", "photo-2"])
        #expect(try fresh.fetch(FetchDescriptor<TripHighlight>()).first?.key == plan.id.uuidString)
        #expect(try fresh.fetch(FetchDescriptor<TripDayNote>()).map(\.text) == ["The city woke up slowly today."])
    }

    @Test func handSetDateAndPlaceSurviveABackup() throws {
        let phone = try freshContext()
        let library = MemoryLibrary(context: phone)
        library.addAsset("clip", kind: .video, source: .picker, coordinate: nil)
        let bondi = CLLocationCoordinate2D(latitude: -33.8908, longitude: 151.2743)
        library.setDateAndPlace(for: "clip", date: noon, coordinate: bondi)

        let file = try BackupFile.decode(try Backup.make(context: phone).encoded())
        let newPhone = try freshContext()
        _ = Backup.restore(file, into: newPhone, assetExists: { _ in true })

        let entry = MemoryLibrary(context: newPhone).entry(for: "clip")
        #expect(entry?.takenAt == noon)
        #expect(entry?.placeSetByHand == true)
        #expect(entry?.latitude == bondi.latitude)
    }
}

