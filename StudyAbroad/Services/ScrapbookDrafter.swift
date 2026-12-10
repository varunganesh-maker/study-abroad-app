import Foundation
import SwiftData

/// Makes the first draft of a scrapbook from the memories in its time period: a cover, then pages
/// for each day. Pure (no database, no Photos), so it's unit-tested.
enum ScrapbookDrafter {
    /// A page before it's saved.
    struct Page: Equatable {
        var template: ScrapbookTemplate
        var title: String
        var keys: [String]
    }

    /// Most memories a day gets in the draft, so a 300-photo day doesn't become 75 pages.
    static let perDay = 6

    /// `period` nil = a blank scrapbook (just an empty cover). Memories outside the period, or with no
    /// date, are left out. `starred` and `captioned` are memory keys that should win a spot first.
    static func draft(period: TripSpan?, memories: [PhotoMemory], starred: Set<String> = [],
                      captioned: Set<String> = [], perDay: Int = perDay,
                      calendar: Calendar = .current, locale: Locale = .current) -> [Page] {
        guard let period else { return [Page(template: .cover, title: "", keys: [])] }
        let inPeriod = TripMemories.memories(in: period, from: memories, calendar: calendar)
        let cover = coverMemory(inPeriod, starred: starred, captioned: captioned)
        var pages = [Page(template: .cover, title: "", keys: cover.map { [$0.id] } ?? [])]

        let byDay = Dictionary(grouping: inPeriod) { calendar.startOfDay(for: $0.takenAt ?? .distantPast) }
        for day in byDay.keys.sorted() {
            let picked = pick(byDay[day] ?? [], limit: perDay, starred: starred, captioned: captioned)
            pages += pagesForDay(picked, title: dayTitle(day, calendar: calendar, locale: locale))
        }
        return pages
    }

    /// The cover photo: a starred photo, else a captioned one, else the first photo, else the first video.
    static func coverMemory(_ memories: [PhotoMemory], starred: Set<String>, captioned: Set<String>) -> PhotoMemory? {
        let media = memories.filter { !$0.isNote }
        return media.first { $0.isPhoto && starred.contains($0.id) }
            ?? media.first { $0.isPhoto && captioned.contains($0.id) }
            ?? media.first(where: \.isPhoto)
            ?? media.first
    }

    /// Picks at most `limit` of one day's memories, keeping time order. Starred, captioned, notes
    /// and videos (in that order) get spots first; the rest are spread evenly across the day.
    static func pick(_ day: [PhotoMemory], limit: Int, starred: Set<String>, captioned: Set<String>) -> [PhotoMemory] {
        guard day.count > limit else { return day }
        func score(_ memory: PhotoMemory) -> Int {
            if starred.contains(memory.id) { return 4 }
            if captioned.contains(memory.id) { return 3 }
            if memory.isNote { return 2 }
            if memory.isVideo { return 1 }
            return 0
        }
        let ranked = day.enumerated().filter { score($0.element) > 0 }
            .sorted { score($0.element) != score($1.element) ? score($0.element) > score($1.element) : $0.offset < $1.offset }
        var chosen = Set(ranked.prefix(limit).map(\.offset))
        let rest = day.indices.filter { !chosen.contains($0) }
        let spots = limit - chosen.count
        if spots > 0 {
            // Evenly spaced: the middle of each of `spots` equal slices of the rest.
            for slot in 0..<spots {
                chosen.insert(rest[(slot * 2 + 1) * rest.count / (spots * 2)])
            }
        }
        return chosen.sorted().map { day[$0] }
    }

    /// Notes get a Journal page each; photos and videos go four to a Polaroids page, and a single one
    /// left over gets a Feature page.
    static func pagesForDay(_ memories: [PhotoMemory], title: String) -> [Page] {
        var pages: [Page] = []
        var media: [String] = []
        func flush() {
            var start = 0
            while start < media.count {
                let chunk = Array(media[start..<min(start + 4, media.count)])
                pages.append(Page(template: chunk.count == 1 ? .feature : .polaroids, title: title, keys: chunk))
                start += 4
            }
            media = []
        }
        for memory in memories {
            if memory.isNote {
                flush()
                pages.append(Page(template: .journal, title: title, keys: [memory.id]))
            } else {
                media.append(memory.id)
            }
        }
        flush()
        return pages
    }

    /// "Sat, Feb 15".
    static func dayTitle(_ day: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        day.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// Saves scrapbooks and their pages.
@MainActor
enum ScrapbookMaker {
    /// A new scrapbook with its drafted pages. `period` nil = blank.
    @discardableResult
    static func create(title: String, period: TripSpan?, tripID: UUID? = nil, memories: [PhotoMemory],
                       starred: Set<String> = [], captioned: Set<String> = [], into context: ModelContext) -> Scrapbook {
        let book = Scrapbook(title: title, period: period)
        book.tripID = tripID?.uuidString ?? ""
        context.insert(book)
        let drafts = ScrapbookDrafter.draft(period: period, memories: memories, starred: starred, captioned: captioned)
        for (index, draft) in drafts.enumerated() {
            context.insert(ScrapbookPage(scrapbookID: book.id, order: index, template: draft.template,
                                         title: draft.title, keys: draft.keys))
        }
        try? context.save()
        return book
    }

    /// A trip's scrapbook, drafted from the trip's dates with its starred memories first.
    @discardableResult
    static func create(trip: Trip, title: String = "", highlights: [TripHighlight], store: MemoryStore,
                       into context: ModelContext) -> Scrapbook {
        create(title: title.isEmpty ? trip.name : title, period: trip.span, tripID: trip.id,
               memories: store.cities.flatMap(\.memories),
               starred: Set(highlights.filter { $0.tripID == trip.id && $0.kind == .memory }.map(\.key)),
               captioned: ScrapbookMemories.captioned(store), into: context)
    }

    /// Deletes a scrapbook and its pages (the photos and notes themselves are untouched).
    static func delete(_ book: Scrapbook, context: ModelContext) {
        let id = book.id
        let pages = (try? context.fetch(FetchDescriptor<ScrapbookPage>(predicate: #Predicate { $0.scrapbookID == id }))) ?? []
        for page in pages { context.delete(page) }
        context.delete(book)
        try? context.save()
    }

    /// Renumbers pages 0, 1, 2… in the given order.
    static func renumber(_ pages: [ScrapbookPage]) {
        for (index, page) in pages.enumerated() where page.order != index { page.order = index }
    }
}
