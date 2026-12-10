import Foundation
import SwiftData

// Scrapbooks (v1, Dec 2026): a notebook for a time period (or a blank one) mixing photos, videos
// and notes, one template per page. Pages hold pointers to memories (Photos `localIdentifier`s or
// "note-…" keys), never copies, and never the words of a note.
//
// Like Trip, every property has a default, there are no unique constraints and pages point at their
// scrapbook by `scrapbookID`, so iCloud sync can be switched on later without a migration.

/// One scrapbook, e.g. "Melbourne & Great Ocean Road", Feb 14-18, or a blank one with no dates.
@Model
final class Scrapbook {
    var id: UUID = UUID()
    var title: String = ""
    /// false = started blank, with no time period.
    var hasPeriod: Bool = false
    var startDate: Date = Date.now
    /// Last day, inclusive.
    var endDate: Date = Date.now
    /// The trip it was drafted from, as a UUID string; "" = none.
    var tripID: String = ""
    var createdAt: Date = Date.now

    init(title: String, period: TripSpan?) {
        self.title = title
        if let period {
            hasPeriod = true
            startDate = period.start
            endDate = max(period.start, period.end)
        }
    }

    var period: TripSpan? { hasPeriod ? TripSpan(start: startDate, end: endDate) : nil }
}

/// One page of a scrapbook. Ordered by `order`.
@Model
final class ScrapbookPage {
    var id: UUID = UUID()
    var scrapbookID: UUID = UUID()
    var order: Int = 0
    /// See `ScrapbookTemplate`.
    var templateRaw: String = ScrapbookTemplate.polaroids.rawValue
    /// The page's heading, e.g. "Sat, Feb 15".
    var title: String = ""
    /// Your own words on the page (any length).
    var text: String = ""
    /// The memories on the page, one key per line, in order.
    var memoryKeysText: String = ""

    init(scrapbookID: UUID, order: Int, template: ScrapbookTemplate, title: String = "", keys: [String] = []) {
        self.scrapbookID = scrapbookID
        self.order = order
        self.templateRaw = template.rawValue
        self.title = title
        self.memoryKeysText = keys.joined(separator: "\n")
    }

    var template: ScrapbookTemplate {
        get { ScrapbookTemplate(rawValue: templateRaw) ?? .polaroids }
        set { templateRaw = newValue.rawValue }
    }

    var memoryKeys: [String] {
        get { memoryKeysText.split(separator: "\n").map(String.init) }
        set { memoryKeysText = newValue.filter { !$0.isEmpty && !$0.contains("\n") }.joined(separator: "\n") }
    }
}

/// Page layouts, all built from the "Field kit" pieces in Varun's Figma (card, washi tape, divider,
/// Moments polaroids).
enum ScrapbookTemplate: String, CaseIterable, Codable {
    /// One big taped photo, the title and the dates.
    case cover
    /// One photo or video, large, with its caption.
    case feature
    /// Two to four taped polaroids with handwritten captions.
    case polaroids
    /// A note (text or voice) with your words, and optionally one photo.
    case journal

    var name: String {
        switch self {
        case .cover: "Cover"
        case .feature: "Feature"
        case .polaroids: "Polaroids"
        case .journal: "Journal"
        }
    }

    var blurb: String {
        switch self {
        case .cover: "One big photo, title and dates"
        case .feature: "One photo or video, large"
        case .polaroids: "Up to four taped polaroids"
        case .journal: "A note and your words"
        }
    }

    var icon: String {
        switch self {
        case .cover: "book.closed"
        case .feature: "photo"
        case .polaroids: "square.grid.2x2"
        case .journal: "text.quote"
        }
    }

    /// How many memories the page shows (extra ones stay saved but aren't drawn).
    var capacity: Int {
        switch self {
        case .cover, .feature: 1
        case .polaroids: 4
        case .journal: 2
        }
    }
}
