import CoreLocation
import Foundation
import Photos
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A backup of everything the app adds on top of your camera roll: captions, notes (with voice
/// recordings), removed memories, ratings and recaps, the want-to-go list, trips, and the auto-add setting.
/// Photos and videos themselves are NOT in it (they're already in Photos / iCloud Photos).
///
/// Without the paid developer account there's no iCloud sync, so this file is the safety net:
/// save it to Files or iCloud Drive, and restore it after reinstalling or on a new phone.
struct BackupFile: Codable, Equatable {
    static let currentVersion = 1

    struct Memory: Codable, Equatable {
        var key: String
        var kind: String
        var source: String
        var caption: String
        var isHidden: Bool
        var latitude: Double?
        var longitude: Double?
        var takenAt: Date?
        var addedAt: Date
        var duration: Double
        /// Photos' cross-device id for camera roll items, so a restore on a new phone can find them.
        var cloudID: String?
        /// Voice notes: the recording itself.
        var audio: Data?
        /// A photo/video you moved by hand ("Set date & place"). Missing in older backups.
        var placeSetByHand: Bool?
    }

    struct Place: Codable, Equatable {
        var latitude: Double
        var longitude: Double
        var arrival: Date
        var departure: Date
        var placeName: String
        var area: String?
        var city: String?
        var rating: Double?
        var recap: String
        var status: String
        /// Added Dec 2026; older backups don't have it.
        var category: String?
    }

    /// A place on your want-to-go list (added Dec 2026; older backups don't have any).
    struct WantToGo: Codable, Equatable {
        var name: String
        var category: String
        var latitude: Double
        var longitude: Double
        var city: String
        var addedAt: Date
    }

    /// A trip with its legs, itinerary and highlights (added Dec 2026; older backups don't have any).
    struct TripRecord: Codable, Equatable {
        struct Leg: Codable, Equatable {
            var order: Int
            var name: String
            var region: String?
            var country: String
            var countryCode: String
            var latitude: Double
            var longitude: Double
            var startDate: Date
            var endDate: Date
            var isStop: Bool
            var theme: String
        }

        struct Event: Codable, Equatable {
            var id: UUID
            var start: Date
            var end: Date
            var title: String
            var placeName: String
            var latitude: Double?
            var longitude: Double?
            var note: String
            var photoKeys: [String]
            var fromWantToGo: Bool
        }

        struct Star: Codable, Equatable {
            var kind: String
            var key: String
            var addedAt: Date
        }

        var id: UUID
        var name: String
        var startDate: Date
        var endDate: Date
        var coverAssetID: String
        var coverStyle: String
        var places: String?
        var companions: [String]
        var createdAt: Date
        var legs: [Leg]
        var events: [Event]
        var highlights: [Star]
        /// Day notes by day ("yyyy-MM-dd"); added Dec 10, older backups don't have them.
        var dayNotes: [String: String]?
    }

    /// A scrapbook and its pages (added Dec 2026; older backups don't have any). Pages hold Photos
    /// keys only, never photo copies.
    struct ScrapbookRecord: Codable, Equatable {
        struct Page: Codable, Equatable {
            var id: UUID
            var order: Int
            var title: String
            var layout: String
            var customFrames: [SlotFrame]
            var slots: [PageSlot]
            var note: String
            var isStarred: Bool
            /// Map snippets and songs on the page (added Dec 17 2026; missing in older backups).
            var extras: [PageExtra]?
        }

        var id: UUID
        var title: String
        var subtitle: String
        var hasPeriod: Bool
        var startDate: Date
        var endDate: Date
        var tripID: String
        var createdAt: Date
        var isFavorite: Bool
        var baseLayout: String
        var baseCustomFrames: [SlotFrame]
        var picked: [String]
        var pages: [Page]
    }

    var version: Int = currentVersion
    var exportedAt: Date = .now
    var memories: [Memory] = []
    var visits: [Place] = []
    var wantToGo: [WantToGo]?
    var trips: [TripRecord]?
    var scrapbooks: [ScrapbookRecord]?
    var autoAddMode: String?
    var autoAddStart: Date?
    var autoAddEnd: Date?

    static func decode(_ data: Data) throws -> BackupFile {
        try JSONDecoder().decode(BackupFile.self, from: data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    var summary: String {
        let notes = memories.filter { $0.kind == PhotoMemory.Kind.text.rawValue || $0.kind == PhotoMemory.Kind.voice.rawValue }.count
        let captions = memories.filter { !$0.caption.isEmpty }.count
        let rated = visits.filter { $0.status == Visit.Status.saved.rawValue }.count
        return "\(captions) caption\(captions == 1 ? "" : "s"), \(notes) note\(notes == 1 ? "" : "s"), \(rated) rated place\(rated == 1 ? "" : "s")"
    }
}

/// Makes and restores backups.
@MainActor
enum Backup {
    struct RestoreResult: Equatable {
        var memoriesAdded = 0
        var captionsFilled = 0
        var visitsAdded = 0
        var tripsAdded = 0
        var scrapbooksAdded = 0
        /// Camera roll items in the backup that aren't on this phone's camera roll.
        var notFound = 0

        var message: String {
            var parts = ["Restored \(memoriesAdded) memor\(memoriesAdded == 1 ? "y" : "ies")",
                         "\(captionsFilled) caption\(captionsFilled == 1 ? "" : "s")",
                         "\(visitsAdded) place\(visitsAdded == 1 ? "" : "s")"]
            if tripsAdded > 0 { parts.append("\(tripsAdded) trip\(tripsAdded == 1 ? "" : "s")") }
            if scrapbooksAdded > 0 { parts.append("\(scrapbooksAdded) scrapbook\(scrapbooksAdded == 1 ? "" : "s")") }
            if notFound > 0 { parts.append("\(notFound) photo\(notFound == 1 ? "" : "s") weren't found on this phone") }
            return parts.joined(separator: ", ") + "."
        }
    }

    /// Everything in the database right now. `cloudIDs` maps Photos ids to cross-device ids.
    static func make(context: ModelContext, cloudIDs: [String: String] = [:], rule: AutoAddRule? = nil) -> BackupFile {
        let entries = (try? context.fetch(FetchDescriptor<MemoryEntry>())) ?? []
        let visits = (try? context.fetch(FetchDescriptor<Visit>())) ?? []
        var file = BackupFile()
        file.memories = entries.map { entry in
            BackupFile.Memory(
                key: entry.key, kind: entry.kindRaw, source: entry.sourceRaw, caption: entry.caption,
                isHidden: entry.isHidden, latitude: entry.latitude, longitude: entry.longitude,
                takenAt: entry.takenAt, addedAt: entry.addedAt, duration: entry.duration,
                cloudID: entry.isNote ? nil : cloudIDs[entry.key],
                audio: entry.kind == .voice ? try? Data(contentsOf: VoiceNoteFiles.url(key: entry.key)) : nil,
                placeSetByHand: entry.placeSetByHand ? true : nil
            )
        }
        file.visits = visits.map { visit in
            BackupFile.Place(
                latitude: visit.latitude, longitude: visit.longitude, arrival: visit.arrival,
                departure: visit.departure, placeName: visit.placeName, area: visit.area, city: visit.city,
                rating: visit.rating, recap: visit.recap, status: visit.statusRaw,
                category: visit.categoryRaw.isEmpty ? nil : visit.categoryRaw
            )
        }
        let saved = (try? context.fetch(FetchDescriptor<WantToGoPlace>())) ?? []
        file.wantToGo = saved.isEmpty ? nil : saved.map {
            BackupFile.WantToGo(name: $0.name, category: $0.categoryRaw, latitude: $0.latitude,
                                longitude: $0.longitude, city: $0.city, addedAt: $0.addedAt)
        }
        file.trips = tripRecords(context: context)
        file.scrapbooks = scrapbookRecords(context: context)
        if let rule {
            file.autoAddMode = rule.mode.rawValue
            file.autoAddStart = rule.start
            file.autoAddEnd = rule.end
        }
        return file
    }

    /// Adds what's in the backup to the database without overwriting anything you've changed
    /// since: existing memories only get a caption if theirs is empty; existing visits are skipped.
    /// `localIDs` maps a backup's camera roll keys to ids on this phone (for a new phone);
    /// `assetExists` says whether a camera roll id is on this phone.
    static func restore(
        _ file: BackupFile,
        into context: ModelContext,
        localIDs: [String: String] = [:],
        assetExists: (String) -> Bool = { _ in true }
    ) -> RestoreResult {
        var result = RestoreResult()
        let entries = (try? context.fetch(FetchDescriptor<MemoryEntry>())) ?? []
        var byKey = Dictionary(entries.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        for memory in file.memories {
            let isNote = memory.kind == PhotoMemory.Kind.text.rawValue || memory.kind == PhotoMemory.Kind.voice.rawValue
            // The file could have been edited: only accept well-formed note names (they become file names)
            // and real coordinates.
            if isNote && !isValidNoteKey(memory.key) { continue }
            if let lat = memory.latitude, let lon = memory.longitude,
               !CapturePlacement.isUsable(CLLocationCoordinate2D(latitude: lat, longitude: lon)) { continue }
            var key = memory.key
            if !isNote {
                if !assetExists(key), let mapped = localIDs[key] { key = mapped }
                guard assetExists(key) else {
                    result.notFound += 1
                    continue
                }
            }
            if let existing = byKey[key] {
                if existing.caption.isEmpty && !memory.caption.isEmpty {
                    existing.caption = memory.caption
                    result.captionsFilled += 1
                }
                // A date/place you set by hand comes back too, unless this phone already has its own.
                if !existing.isNote && existing.takenAt == nil && !existing.placeSetByHand {
                    if let takenAt = memory.takenAt { existing.takenAt = takenAt }
                    if memory.placeSetByHand == true, let lat = memory.latitude, let lon = memory.longitude {
                        existing.latitude = lat
                        existing.longitude = lon
                        existing.placeSetByHand = true
                    }
                }
                continue
            }
            let entry = MemoryEntry(key: key, kind: PhotoMemory.Kind(rawValue: memory.kind) ?? .photo,
                                    source: MemoryEntry.Source(rawValue: memory.source) ?? .picker)
            entry.caption = memory.caption
            entry.isHidden = memory.isHidden
            entry.latitude = memory.latitude
            entry.longitude = memory.longitude
            entry.takenAt = memory.takenAt
            entry.placeSetByHand = !isNote && memory.placeSetByHand == true
            entry.addedAt = memory.addedAt
            entry.duration = memory.duration
            if entry.kind == .voice, let audio = memory.audio { try? audio.write(to: VoiceNoteFiles.url(key: key)) }
            context.insert(entry)
            byKey[key] = entry
            result.memoriesAdded += 1
            if !isNote && !memory.caption.isEmpty { result.captionsFilled += 1 }
        }

        let visits = (try? context.fetch(FetchDescriptor<Visit>())) ?? []
        for place in file.visits {
            guard CapturePlacement.isUsable(CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
            else { continue }
            let duplicate = visits.contains {
                abs($0.arrival.timeIntervalSince(place.arrival)) < 60
                    && abs($0.latitude - place.latitude) < 0.0005 && abs($0.longitude - place.longitude) < 0.0005
            }
            guard !duplicate else { continue }
            let visit = Visit(coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                              arrival: place.arrival, departure: place.departure)
            visit.placeName = place.placeName
            visit.area = place.area
            visit.city = place.city
            visit.rating = place.rating.map { min(10, max(0, $0)) }
            visit.recap = place.recap
            visit.statusRaw = place.status
            visit.categoryRaw = place.category ?? ""
            context.insert(visit)
            result.visitsAdded += 1
        }

        let saved = (try? context.fetch(FetchDescriptor<WantToGoPlace>())) ?? []
        for place in file.wantToGo ?? [] {
            let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            guard CapturePlacement.isUsable(coordinate),
                  !saved.contains(where: { $0.matches(name: place.name, coordinate: coordinate) })
            else { continue }
            let item = WantToGoPlace(name: place.name, category: place.category, coordinate: coordinate, city: place.city)
            item.addedAt = place.addedAt
            context.insert(item)
        }

        result.tripsAdded = restoreTrips(file.trips ?? [], into: context)
        result.scrapbooksAdded = restoreScrapbooks(file.scrapbooks ?? [], into: context, localIDs: localIDs,
                                                   assetExists: assetExists)
        try? context.save()
        return result
    }

    // MARK: Trips

    private static func tripRecords(context: ModelContext) -> [BackupFile.TripRecord]? {
        let trips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        guard !trips.isEmpty else { return nil }
        let legs = (try? context.fetch(FetchDescriptor<TripLeg>())) ?? []
        let events = (try? context.fetch(FetchDescriptor<ItineraryItem>())) ?? []
        let stars = (try? context.fetch(FetchDescriptor<TripHighlight>())) ?? []
        let notes = (try? context.fetch(FetchDescriptor<TripDayNote>())) ?? []
        return trips.sorted { $0.startDate < $1.startDate }.map { trip in
            BackupFile.TripRecord(
                id: trip.id, name: trip.name, startDate: trip.startDate, endDate: trip.endDate,
                coverAssetID: trip.coverAssetID, coverStyle: trip.coverStyleRaw, places: trip.placesText, companions: trip.companions,
                createdAt: trip.createdAt,
                legs: legs.filter { $0.tripID == trip.id }.sorted { $0.order < $1.order }.map {
                    .init(order: $0.order, name: $0.name, region: $0.region, country: $0.country, countryCode: $0.countryCode,
                          latitude: $0.latitude, longitude: $0.longitude, startDate: $0.startDate,
                          endDate: $0.endDate, isStop: $0.isStop, theme: $0.themeRaw)
                },
                events: events.filter { $0.tripID == trip.id }.sorted { $0.start < $1.start }.map {
                    .init(id: $0.id, start: $0.start, end: $0.end, title: $0.title, placeName: $0.placeName,
                          latitude: $0.latitude, longitude: $0.longitude, note: $0.note,
                          photoKeys: $0.photoKeys, fromWantToGo: $0.fromWantToGo)
                },
                highlights: stars.filter { $0.tripID == trip.id }.map {
                    .init(kind: $0.kindRaw, key: $0.key, addedAt: $0.addedAt)
                },
                dayNotes: dayNotes(notes.filter { $0.tripID == trip.id })
            )
        }
    }

    private static func dayNotes(_ notes: [TripDayNote]) -> [String: String]? {
        let filled = notes.filter { !$0.text.isEmpty }
        guard !filled.isEmpty else { return nil }
        return Dictionary(filled.map { ($0.dayKey, $0.text) }, uniquingKeysWith: { first, _ in first })
    }

    /// Adds trips that aren't on the phone yet (matched by id); trips already here are left alone.
    @discardableResult
    private static func restoreTrips(_ records: [BackupFile.TripRecord], into context: ModelContext) -> Int {
        let existing = Set(((try? context.fetch(FetchDescriptor<Trip>())) ?? []).map(\.id))
        var added = 0
        for record in records where !existing.contains(record.id) {
            added += 1
            let trip = Trip(name: record.name, startDate: record.startDate, endDate: record.endDate)
            trip.id = record.id
            trip.coverAssetID = record.coverAssetID
            trip.coverStyleRaw = Trip.CoverStyle(rawValue: record.coverStyle)?.rawValue ?? Trip.CoverStyle.photoAndMap.rawValue
            trip.placesText = record.places ?? ""
            trip.companions = record.companions
            trip.createdAt = record.createdAt
            context.insert(trip)
            for leg in record.legs {
                let coordinate = CLLocationCoordinate2D(latitude: leg.latitude, longitude: leg.longitude)
                guard CapturePlacement.isUsable(coordinate) else { continue }
                let item = TripLeg(tripID: trip.id, order: leg.order, name: leg.name, coordinate: coordinate,
                                   startDate: leg.startDate, endDate: leg.endDate)
                item.region = leg.region ?? ""
                item.country = leg.country
                item.countryCode = leg.countryCode
                item.isStop = leg.isStop
                item.themeRaw = leg.theme
                context.insert(item)
            }
            for event in record.events {
                let item = ItineraryItem(tripID: trip.id, start: event.start, end: event.end, title: event.title)
                item.id = event.id
                item.placeName = event.placeName
                if let lat = event.latitude, let lon = event.longitude,
                   CapturePlacement.isUsable(CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
                    item.latitude = lat
                    item.longitude = lon
                }
                item.note = event.note
                item.photoKeys = event.photoKeys
                item.fromWantToGo = event.fromWantToGo
                context.insert(item)
            }
            for star in record.highlights {
                guard let kind = TripHighlight.Kind(rawValue: star.kind) else { continue }
                let item = TripHighlight(tripID: trip.id, kind: kind, key: star.key)
                item.addedAt = star.addedAt
                context.insert(item)
            }
            for (day, text) in record.dayNotes ?? [:] where !text.isEmpty {
                context.insert(TripDayNote(tripID: trip.id, dayKey: day, text: text))
            }
        }
        return added
    }

    // MARK: Scrapbooks

    private static func scrapbookRecords(context: ModelContext) -> [BackupFile.ScrapbookRecord]? {
        let books = (try? context.fetch(FetchDescriptor<Scrapbook>())) ?? []
        guard !books.isEmpty else { return nil }
        let pages = (try? context.fetch(FetchDescriptor<ScrapbookPage>())) ?? []
        return books.sorted { $0.createdAt < $1.createdAt }.map { book in
            BackupFile.ScrapbookRecord(
                id: book.id, title: book.title, subtitle: book.subtitle, hasPeriod: book.hasPeriod,
                startDate: book.startDate, endDate: book.endDate, tripID: book.tripID, createdAt: book.createdAt,
                isFavorite: book.isFavorite, baseLayout: book.baseLayoutRaw, baseCustomFrames: book.baseCustomFrames,
                picked: book.pickedKeys,
                pages: pages.filter { $0.scrapbookID == book.id }.sorted { $0.order < $1.order }.map {
                    .init(id: $0.id, order: $0.order, title: $0.title, layout: $0.layoutRaw, customFrames: $0.customFrames,
                          slots: $0.slots, note: $0.note, isStarred: $0.isStarred,
                          extras: $0.extras.isEmpty ? nil : $0.extras)
                }
            )
        }
    }

    /// Adds scrapbooks that aren't on the phone yet (matched by id). The file could have been edited,
    /// so everything is checked: keys must be on this phone (under their old id or this phone's id),
    /// layouts must be known, custom slots are kept on the page, and a bad trip id is dropped.
    private static func restoreScrapbooks(_ records: [BackupFile.ScrapbookRecord], into context: ModelContext,
                                          localIDs: [String: String], assetExists: (String) -> Bool) -> Int {
        let existing = Set(((try? context.fetch(FetchDescriptor<Scrapbook>())) ?? []).map(\.id))
        func key(_ raw: String) -> String { restoredKeys([raw], localIDs: localIDs, assetExists: assetExists).first ?? "" }
        var added = 0
        for record in records where !existing.contains(record.id) {
            added += 1
            let book = Scrapbook(title: record.title,
                                 period: record.hasPeriod ? TripSpan(start: record.startDate, end: record.endDate) : nil)
            book.id = record.id
            book.subtitle = record.subtitle
            book.tripID = UUID(uuidString: record.tripID)?.uuidString ?? ""
            book.createdAt = record.createdAt
            book.isFavorite = record.isFavorite
            book.baseLayout = PageLayout(rawValue: record.baseLayout) ?? .oneBig
            book.baseCustomFrames = Array(record.baseCustomFrames.prefix(PageLayout.maxCustomSlots)).map(\.clamped)
            book.pickedKeys = restoredKeys(record.picked, localIDs: localIDs, assetExists: assetExists)
            context.insert(book)
            for (index, page) in record.pages.sorted(by: { $0.order < $1.order }).enumerated() {
                let layout = PageLayout(rawValue: page.layout) ?? .oneBig
                let frames = Array(page.customFrames.prefix(PageLayout.maxCustomSlots)).map(\.clamped)
                let slots = page.slots.map { PageSlot(key: key($0.key), note: String($0.note.prefix(10_000))) }
                let item = ScrapbookPage(scrapbookID: book.id, order: index, layout: layout,
                                         customFrames: layout == .custom ? frames : [], slots: slots)
                item.id = page.id
                item.title = String(page.title.prefix(500))
                item.note = String(page.note.prefix(10_000))
                item.isStarred = page.isStarred
                // Through the same checks as a page's own JSON (links, sizes, at most a few).
                item.extras = PageExtra.decode(PageExtra.encode(page.extras ?? []))
                context.insert(item)
            }
        }
        return added
    }

    /// Photos keys that are safe and on this phone, in order, mapped to this phone's ids. Note keys
    /// ("note-…") never go on pages, so they're dropped too.
    static func restoredKeys(_ keys: [String], localIDs: [String: String], assetExists: (String) -> Bool) -> [String] {
        keys.compactMap { key in
            guard ScrapbookKeys.isUsable(key), !key.hasPrefix("note-") else { return nil }
            if assetExists(key) { return key }
            if let mapped = localIDs[key], assetExists(mapped) { return mapped }
            return nil
        }
    }

    /// "note-" followed by a UUID, nothing else (so it can't point outside the voice notes folder).
    nonisolated static func isValidNoteKey(_ key: String) -> Bool {
        guard key.hasPrefix("note-") else { return false }
        return UUID(uuidString: String(key.dropFirst(5))) != nil
    }

    // MARK: Photos ids that work across phones

    /// Slow for big libraries, so call it off the main thread; asks Photos 500 ids at a time.
    nonisolated static func cloudIDs(for localIDs: [String]) -> [String: String] {
        var result: [String: String] = [:]
        var start = 0
        while start < localIDs.count {
            let chunk = Array(localIDs[start..<min(start + 500, localIDs.count)])
            let mappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: chunk)
            for (local, mapping) in mappings {
                if case .success(let cloud) = mapping { result[local] = cloud.stringValue }
            }
            start += 500
        }
        return result
    }

    /// For a backup's camera roll items that aren't on this phone under their old id,
    /// asks Photos for this phone's id (works when both phones use iCloud Photos).
    static func localIDs(for file: BackupFile) -> [String: String] {
        let missing = file.memories.filter { $0.cloudID != nil && !assetExists($0.key) }
        guard !missing.isEmpty else { return [:] }
        let clouds = missing.compactMap { $0.cloudID.map(PHCloudIdentifier.init(stringValue:)) }
        let mappings = PHPhotoLibrary.shared().localIdentifierMappings(for: clouds)
        var byCloud: [String: String] = [:]
        for (cloud, mapping) in mappings {
            if case .success(let local) = mapping { byCloud[cloud.stringValue] = local }
        }
        var result: [String: String] = [:]
        for memory in missing {
            if let cloud = memory.cloudID, let local = byCloud[cloud] { result[memory.key] = local }
        }
        return result
    }

    static func assetExists(_ id: String) -> Bool {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).count > 0
    }

    static var suggestedFilename: String {
        "Study Abroad backup \(Date.now.formatted(.iso8601.year().month().day()))"
    }
}

/// Lets the system "Save to Files" sheet write the backup.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
