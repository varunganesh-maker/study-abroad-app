import CoreLocation
import Foundation
import SwiftData

/// The scrapbook's page logic, kept pure (no database, no Photos) so it's unit-tested: filling pages,
/// moving, swapping, replacing and removing photos, and changing a page's layout.
/// A book is handled as `[[PageSlot]]`: one array of slots per page, in page order.
enum ScrapbookEditor {
    /// One slot: page index and slot index.
    struct Spot: Hashable {
        var page: Int
        var slot: Int
    }

    /// Autofill: items in the order they were picked, `capacity` per page. Always at least one page.
    static func autofill(_ keys: [String], capacity: Int) -> [[PageSlot]] {
        let size = max(1, capacity)
        guard !keys.isEmpty else { return [PageSlot.fitted([], count: size)] }
        return stride(from: 0, to: keys.count, by: size).map { start in
            PageSlot.fitted(keys[start..<min(start + size, keys.count)].map { PageSlot(key: $0) }, count: size)
        }
    }

    /// "I'll fill it myself": enough empty pages for every item. Always at least one page.
    static func emptyPages(itemCount: Int, capacity: Int) -> [[PageSlot]] {
        let size = max(1, capacity)
        let count = max(1, (itemCount + size - 1) / size)
        return Array(repeating: PageSlot.fitted([], count: size), count: count)
    }

    static func isValid(_ spot: Spot, in pages: [[PageSlot]]) -> Bool {
        pages.indices.contains(spot.page) && pages[spot.page].indices.contains(spot.slot)
    }

    /// Two photos trade places. Each keeps its own note (the note is about that photo).
    static func swap(_ a: Spot, _ b: Spot, in pages: inout [[PageSlot]]) {
        guard isValid(a, in: pages), isValid(b, in: pages), a != b else { return }
        let first = pages[a.page][a.slot]
        pages[a.page][a.slot] = pages[b.page][b.slot]
        pages[b.page][b.slot] = first
    }

    /// Moves a photo (and its note) into an empty spot; the old spot becomes empty.
    /// Returns false (and changes nothing) if the target isn't empty.
    @discardableResult
    static func move(from: Spot, to: Spot, in pages: inout [[PageSlot]]) -> Bool {
        guard isValid(from, in: pages), isValid(to, in: pages), from != to,
              !pages[from.page][from.slot].isEmpty, pages[to.page][to.slot].isEmpty else { return false }
        pages[to.page][to.slot] = pages[from.page][from.slot]
        pages[from.page][from.slot] = PageSlot()
        return true
    }

    /// Puts a different photo in the same spot. The old photo's note goes with it.
    static func replace(_ spot: Spot, with key: String, in pages: inout [[PageSlot]]) {
        guard isValid(spot, in: pages), ScrapbookKeys.isUsable(key) else { return }
        pages[spot.page][spot.slot] = PageSlot(key: key)
    }

    /// Empties a spot (the photo stays in Photos and in the book's tray).
    static func remove(_ spot: Spot, in pages: inout [[PageSlot]]) {
        guard isValid(spot, in: pages) else { return }
        pages[spot.page][spot.slot] = PageSlot()
    }

    /// A page switching to a layout with `count` slots: its photos keep their order (and notes) and
    /// move up into the first slots. Photos that no longer fit come back as `overflow`.
    static func relayout(_ slots: [PageSlot], count: Int) -> (slots: [PageSlot], overflow: [String]) {
        let filled = slots.filter { !$0.isEmpty }
        let size = max(1, count)
        return (PageSlot.fitted(Array(filled.prefix(size)), count: size), filled.dropFirst(size).map(\.key))
    }

    /// Fills the empty spots of one page with `keys`, in order. Returns the keys that didn't fit.
    static func fill(_ slots: inout [PageSlot], with keys: [String]) -> [String] {
        var waiting = keys[...]
        for index in slots.indices where slots[index].isEmpty {
            guard let key = waiting.popFirst() else { break }
            slots[index] = PageSlot(key: key)
        }
        return Array(waiting)
    }

    /// Picked items that aren't on any page yet, in picking order.
    static func unplaced(picked: [String], pages: [[PageSlot]]) -> [String] {
        let placed = Set(pages.flatMap { $0.map(\.key) })
        return picked.filter { !placed.contains($0) }
    }

    static func openSpots(_ slots: [PageSlot]) -> Int { slots.filter(\.isEmpty).count }
}

/// Notes you already wrote that fit a photo (Figma "Add note · Trip match"): its own caption, text
/// notes from the same day nearby, and the recap of a place you rated there that day.
enum NoteMatcher {
    struct Suggestion: Identifiable, Equatable {
        var id: String
        var title: String
        /// e.g. "FLINDERS STREET · FEB 15" or "YOUR CAPTION".
        var label: String
        var body: String

        /// What goes on the page when you pick it.
        var text: String { body.isEmpty ? title : (title.isEmpty ? body : "\(title)\n\(body)") }
    }

    struct Place {
        var name: String
        var coordinate: CLLocationCoordinate2D
        var arrival: Date
        var recap: String
    }

    static func suggestions(for memory: PhotoMemory, caption: String, notes: [(memory: PhotoMemory, text: String)],
                            places: [Place], calendar: Calendar = .current, locale: Locale = .current) -> [Suggestion] {
        var result: [Suggestion] = []
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCaption.isEmpty {
            result.append(split(trimmedCaption, id: "caption", label: "Your caption"))
        }
        guard let date = memory.takenAt else { return result }
        func day(_ d: Date) -> String {
            d.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.abbreviated).day())
        }
        for place in places where calendar.isDate(place.arrival, inSameDayAs: date)
            && PlaceDetails.meters(place.coordinate, memory.coordinate) <= 200 {
            let recap = place.recap.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !recap.isEmpty else { continue }
            result.append(Suggestion(id: "place-\(place.arrival.timeIntervalSince1970)", title: place.name,
                                     label: "\(place.name) · \(day(place.arrival))", body: recap))
        }
        for note in notes where note.memory.id != memory.id {
            guard let noteDate = note.memory.takenAt, calendar.isDate(noteDate, inSameDayAs: date),
                  PlaceDetails.meters(note.memory.coordinate, memory.coordinate) <= 500 else { continue }
            let text = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            result.append(split(text, id: note.memory.id, label: "Note · \(day(noteDate))"))
        }
        return Array(result.prefix(4))
    }

    /// First line = title, the rest = body.
    private static func split(_ text: String, id: String, label: String) -> Suggestion {
        let title = text.firstLine
        let body = text.dropFirst(title.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return Suggestion(id: id, title: title, label: label, body: body)
    }
}

extension String {
    /// The first line, without spaces around it ("Blue hour, Flinders" from a two-line note).
    var firstLine: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix { !$0.isNewline })
    }
}

/// Saves scrapbooks and their pages.
@MainActor
enum ScrapbookMaker {
    /// A new scrapbook from the picked items: autofilled, or with empty pages to fill yourself.
    @discardableResult
    static func create(title: String, subtitle: String = "", period: TripSpan?, tripID: UUID? = nil,
                       picked: [String], layout: PageLayout, customFrames: [SlotFrame] = [],
                       autofill: Bool, into context: ModelContext) -> Scrapbook {
        let book = Scrapbook(title: title, period: period)
        book.subtitle = subtitle
        book.tripID = tripID?.uuidString ?? ""
        book.baseLayout = layout
        book.baseCustomFrames = layout == .custom ? customFrames : []
        book.pickedKeys = picked
        context.insert(book)
        let capacity = PageLayout.slotCount(layout, custom: customFrames)
        let keys = book.pickedKeys
        let pages = autofill ? ScrapbookEditor.autofill(keys, capacity: capacity)
                             : ScrapbookEditor.emptyPages(itemCount: keys.count, capacity: capacity)
        for (index, slots) in pages.enumerated() {
            context.insert(ScrapbookPage(scrapbookID: book.id, order: index, layout: layout,
                                         customFrames: book.baseCustomFrames, slots: slots))
        }
        try? context.save()
        return book
    }

    /// A blank page at the end, in the book's base layout.
    @discardableResult
    static func addPage(to book: Scrapbook, after pages: [ScrapbookPage], context: ModelContext) -> ScrapbookPage {
        let page = ScrapbookPage(scrapbookID: book.id, order: (pages.map(\.order).max() ?? -1) + 1,
                                 layout: book.baseLayout, customFrames: book.baseCustomFrames)
        context.insert(page)
        try? context.save()
        return page
    }

    /// Deletes a page; its photos go back to the tray (nothing is deleted from Photos).
    static func delete(_ page: ScrapbookPage, from pages: [ScrapbookPage], context: ModelContext) {
        context.delete(page)
        renumber(pages.filter { $0.id != page.id })
        try? context.save()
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

    /// Runs a book-wide edit on the pages' slots and saves the pages that changed.
    static func edit(_ pages: [ScrapbookPage], context: ModelContext, _ change: (inout [[PageSlot]]) -> Void) {
        let before = pages.map(\.slots)
        var after = before
        change(&after)
        for (index, page) in pages.enumerated() where index < after.count && after[index] != before[index] {
            page.slots = after[index]
        }
        try? context.save()
    }

    /// Changes one page's layout. Photos that no longer fit go back to the book's tray.
    static func setLayout(_ layout: PageLayout, customFrames: [SlotFrame] = [], on page: ScrapbookPage,
                          in book: Scrapbook, context: ModelContext) {
        let frames = layout == .custom ? customFrames : []
        let old = page.slots // read before the layout changes (slots are cut to the layout's size)
        let result = ScrapbookEditor.relayout(old, count: PageLayout.slotCount(layout, custom: frames))
        page.layout = layout
        page.customFrames = frames
        // Notes on the photos pushed off wait with them in the tray.
        var notes = book.trayNotes
        for slot in old where result.overflow.contains(slot.key) && !slot.note.isEmpty {
            notes[slot.key] = slot.note
        }
        page.slots = result.slots
        book.trayNotes = notes
        book.pickedKeys = book.pickedKeys + result.overflow
        try? context.save()
    }

    /// Adds photos to a page: its empty spots first, then new pages (in the book's base layout) right
    /// after it. Everything added is also remembered in the book's picks. Returns how many pages were added.
    @discardableResult
    static func add(_ keys: [String], to page: ScrapbookPage, in book: Scrapbook, pages: [ScrapbookPage],
                    context: ModelContext) -> Int {
        let fresh = ScrapbookKeys.clean(keys)
        guard !fresh.isEmpty else { return 0 }
        book.pickedKeys = book.pickedKeys + fresh
        var slots = page.slots
        let rest = ScrapbookEditor.fill(&slots, with: fresh)
        page.slots = slots
        var ordered = pages
        var insertAt = (ordered.firstIndex { $0.id == page.id } ?? ordered.count - 1) + 1
        let newPages = rest.isEmpty ? [] : ScrapbookEditor.autofill(rest, capacity: PageLayout.slotCount(book.baseLayout, custom: book.baseCustomFrames))
        for slots in newPages {
            let added = ScrapbookPage(scrapbookID: book.id, order: 0, layout: book.baseLayout,
                                      customFrames: book.baseCustomFrames, slots: slots)
            context.insert(added)
            ordered.insert(added, at: min(insertAt, ordered.count))
            insertAt += 1
        }
        renumber(ordered)
        try? context.save()
        return newPages.count
    }
}
