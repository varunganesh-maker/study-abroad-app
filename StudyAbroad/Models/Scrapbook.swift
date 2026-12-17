import CoreGraphics
import Foundation
import SwiftData

// Scrapbooks (Figma "Scrapbook" frames, Dec 2026): a book of kraft-paper pages. Each page has a
// layout (one of 5 presets, or your own), slots holding photos/videos (Photos `localIdentifier`s,
// never copies), a note on any slot, and one note on the page itself.
//
// Like Trip, every property has a default, there are no unique constraints and pages point at their
// scrapbook by `scrapbookID`, so iCloud sync can be switched on later without a migration. Slots and
// custom layouts are stored as small JSON strings.

/// One scrapbook, e.g. "Great Ocean Road", Feb 14-18.
@Model
final class Scrapbook {
    var id: UUID = UUID()
    var title: String = ""
    /// The small line under the title, e.g. "Melbourne & the coast".
    var subtitle: String = ""
    /// false = started blank, with no dates.
    var hasPeriod: Bool = false
    var startDate: Date = Date.now
    /// Last day, inclusive.
    var endDate: Date = Date.now
    /// The trip it was made from, as a UUID string; "" = none.
    var tripID: String = ""
    var createdAt: Date = Date.now
    var isFavorite: Bool = false
    /// Layout new pages start with (see `PageLayout`).
    var baseLayoutRaw: String = PageLayout.oneBig.rawValue
    /// Slot frames when the base layout is "Make your own" (JSON of [SlotFrame]).
    var baseCustomJSON: String = ""
    /// Everything picked for this book, in the order picked, one key per line. Items not on a page
    /// yet wait in the "Selected media" tray.
    var pickedKeysText: String = ""
    /// Notes of photos waiting in the tray (key → note), e.g. after a smaller layout pushed them off a
    /// page. They go back on with the photo. JSON; "" = none.
    var trayNotesJSON: String = ""

    init(title: String, period: TripSpan?) {
        self.title = title
        if let period {
            hasPeriod = true
            startDate = period.start
            endDate = max(period.start, period.end)
        }
    }

    var period: TripSpan? { hasPeriod ? TripSpan(start: startDate, end: endDate) : nil }

    var baseLayout: PageLayout {
        get { PageLayout(rawValue: baseLayoutRaw) ?? .oneBig }
        set { baseLayoutRaw = newValue.rawValue }
    }

    var baseCustomFrames: [SlotFrame] {
        get { SlotFrame.decode(baseCustomJSON) }
        set { baseCustomJSON = SlotFrame.encode(newValue) }
    }

    var pickedKeys: [String] {
        get { pickedKeysText.split(separator: "\n").map(String.init) }
        set { pickedKeysText = ScrapbookKeys.clean(newValue).joined(separator: "\n") }
    }

    var trayNotes: [String: String] {
        get { (try? JSONDecoder().decode([String: String].self, from: Data(trayNotesJSON.utf8))) ?? [:] }
        set {
            let kept = newValue.filter { !$0.value.isEmpty }
            trayNotesJSON = kept.isEmpty ? "" : (String(data: (try? JSONEncoder().encode(kept)) ?? Data(), encoding: .utf8) ?? "")
        }
    }
}

/// One page. Ordered by `order`.
@Model
final class ScrapbookPage {
    var id: UUID = UUID()
    var scrapbookID: UUID = UUID()
    var order: Int = 0
    /// Heading, e.g. "The long way round". "" = none yet.
    var title: String = ""
    var layoutRaw: String = PageLayout.oneBig.rawValue
    /// Slot frames for "Make your own" (JSON of [SlotFrame]).
    var customJSON: String = ""
    /// The slots, in layout order (JSON of [PageSlot]).
    var slotsJSON: String = ""
    /// The note written on the page itself (not on a photo).
    var note: String = ""
    var isStarred: Bool = false
    /// Things stuck on top of the page: map snippets, songs (JSON of [PageExtra]). "" = none.
    var extrasJSON: String = ""

    init(scrapbookID: UUID, order: Int, layout: PageLayout, customFrames: [SlotFrame] = [], slots: [PageSlot] = []) {
        self.scrapbookID = scrapbookID
        self.order = order
        self.layoutRaw = layout.rawValue
        self.customJSON = SlotFrame.encode(customFrames)
        self.slotsJSON = PageSlot.encode(PageSlot.fitted(slots, count: PageLayout.slotCount(layout, custom: customFrames)))
    }

    var layout: PageLayout {
        get { PageLayout(rawValue: layoutRaw) ?? .oneBig }
        set { layoutRaw = newValue.rawValue }
    }

    var customFrames: [SlotFrame] {
        get { SlotFrame.decode(customJSON) }
        set { customJSON = SlotFrame.encode(newValue) }
    }

    /// Where each slot sits on the page (0-1 of the photo area).
    var frames: [SlotFrame] { PageLayout.frames(layout, custom: customFrames) }

    var slots: [PageSlot] {
        get { PageSlot.fitted(PageSlot.decode(slotsJSON), count: frames.count) }
        set { slotsJSON = PageSlot.encode(newValue) }
    }

    /// Keys of the photos/videos on the page, in slot order.
    var keys: [String] { slots.map(\.key).filter { !$0.isEmpty } }

    var extras: [PageExtra] {
        get { PageExtra.decode(extrasJSON) }
        set { extrasJSON = PageExtra.encode(newValue) }
    }
}

/// Something stuck on a page on top of the photos: a little map of where the page happened, or a
/// song (a pasted Spotify link). Placed by its centre, as fractions (0-1) of the whole page.
struct PageExtra: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case map, song, sticker, stub }

    var id = UUID()
    var kind: Kind
    var x: Double = 0.72
    var y: Double = 0.3
    /// 0.7 to 1.5 of the normal size.
    var scale: Double = 1
    var tilt: Double = 3
    /// Map: the place shown when the page has no photos with a place.
    var latitude: Double?
    var longitude: Double?
    /// Song: the Spotify link ("https://open.spotify.com/track/…").
    var link: String = ""
    /// Song: its name, and the cover picture's address, as Spotify's public page gives them.
    var title: String = ""
    var artworkURL: String = ""
    /// Sticker: which one (`StickerCatalog`), kept in `title`. Ticket stub: its look, the small
    /// line under the title ("SYD → MEL", "Row F · Seat 12") and its date.
    var style: String?
    var detail: String?
    var date: Date?

    static let maxPerPage = 12

    /// Kept on the page and within size limits (an edited backup file can't break a page).
    var clamped: PageExtra {
        var copy = self
        copy.x = min(0.95, max(0.05, x.isFinite ? x : 0.5))
        copy.y = min(0.95, max(0.05, y.isFinite ? y : 0.5))
        copy.scale = min(1.5, max(0.7, scale.isFinite ? scale : 1))
        copy.tilt = min(12, max(-12, tilt.isFinite ? tilt : 0))
        if kind == .song {
            if SpotifyLink(copy.link) == nil { copy.link = "" }
            if !(copy.artworkURL.hasPrefix("https://") && URL(string: copy.artworkURL) != nil) { copy.artworkURL = "" }
            copy.title = String(copy.title.prefix(120))
        }
        if kind == .stub {
            copy.title = String(copy.title.prefix(40))
            copy.detail = copy.detail.map { String($0.prefix(40)) }
            if StubStyle(rawValue: copy.style ?? "") == nil { copy.style = StubStyle.boarding.rawValue }
        }
        return copy
    }

    static func decode(_ json: String) -> [PageExtra] {
        guard !json.isEmpty, let data = json.data(using: .utf8) else { return [] }
        let extras = (try? JSONDecoder().decode([PageExtra].self, from: data)) ?? []
        return Array(extras.map(\.clamped).filter { extra in
            switch extra.kind {
            case .song: !extra.link.isEmpty
            case .sticker: StickerCatalog.sticker(extra.title) != nil
            case .map, .stub: true
            }
        }.prefix(maxPerPage))
    }

    static func encode(_ extras: [PageExtra]) -> String {
        guard !extras.isEmpty else { return "" }
        return (try? JSONEncoder().encode(extras)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// The four ticket stub looks (designed to match the Field Journal: navy, gold, kraft, paper).
enum StubStyle: String, CaseIterable {
    case boarding, train, event, museum

    var name: String {
        switch self {
        case .boarding: "Boarding pass"
        case .train: "Train"
        case .event: "Event"
        case .museum: "Museum"
        }
    }

    var symbol: String {
        switch self {
        case .boarding: "airplane"
        case .train: "tram.fill"
        case .event: "music.note"
        case .museum: "building.columns"
        }
    }

    var header: String {
        switch self {
        case .boarding: "BOARDING PASS"
        case .train: "RAIL TICKET"
        case .event: "ADMIT ONE"
        case .museum: "ADMISSION"
        }
    }
}

/// Stickers you can put on a page, in four sets. A sticker is stored by its id, so the set can
/// grow without changing saved pages.
enum StickerCatalog {
    enum Shape { case badge, word, doodle }

    struct Sticker: Identifiable, Equatable {
        let id: String
        /// SF Symbol for badges and doodles; the words for word stickers.
        let content: String
        let shape: Shape
        let label: String
    }

    static let sets: [(name: String, stickers: [Sticker])] = [
        ("Travel", [
            .init(id: "plane", content: "airplane", shape: .badge, label: "Plane"),
            .init(id: "suitcase", content: "suitcase.fill", shape: .badge, label: "Suitcase"),
            .init(id: "camera", content: "camera.fill", shape: .badge, label: "Camera"),
            .init(id: "pin", content: "mappin.and.ellipse", shape: .badge, label: "Pin"),
            .init(id: "compass", content: "safari.fill", shape: .badge, label: "Compass"),
            .init(id: "globe", content: "globe.asia.australia.fill", shape: .badge, label: "Globe"),
            .init(id: "ferry", content: "ferry.fill", shape: .badge, label: "Ferry"),
            .init(id: "car", content: "car.fill", shape: .badge, label: "Road trip"),
        ]),
        ("Australia", [
            .init(id: "sun", content: "sun.max.fill", shape: .badge, label: "Sun"),
            .init(id: "wave", content: "water.waves", shape: .badge, label: "Surf"),
            .init(id: "beach", content: "beach.umbrella.fill", shape: .badge, label: "Beach"),
            .init(id: "leaf", content: "leaf.fill", shape: .badge, label: "Gum leaf"),
            .init(id: "bird", content: "bird.fill", shape: .badge, label: "Bird"),
            .init(id: "fish", content: "fish.fill", shape: .badge, label: "Reef"),
            .init(id: "gday", content: "G'day", shape: .word, label: "G'day"),
            .init(id: "noworries", content: "No worries", shape: .word, label: "No worries"),
        ]),
        ("Words", [
            .init(id: "bestday", content: "Best day", shape: .word, label: "Best day"),
            .init(id: "wish", content: "Wish you were here", shape: .word, label: "Wish you were here"),
            .init(id: "again", content: "Again!", shape: .word, label: "Again!"),
            .init(id: "firsts", content: "Firsts", shape: .word, label: "Firsts"),
            .init(id: "homesick", content: "Missing home", shape: .word, label: "Missing home"),
            .init(id: "memory", content: "Remember this", shape: .word, label: "Remember this"),
        ]),
        ("Doodles", [
            .init(id: "star", content: "star.fill", shape: .doodle, label: "Star"),
            .init(id: "heart", content: "heart.fill", shape: .doodle, label: "Heart"),
            .init(id: "sparkles", content: "sparkles", shape: .doodle, label: "Sparkles"),
            .init(id: "arrow", content: "arrow.turn.right.down", shape: .doodle, label: "Arrow"),
            .init(id: "scribble", content: "scribble.variable", shape: .doodle, label: "Scribble"),
            .init(id: "smile", content: "face.smiling", shape: .doodle, label: "Smile"),
        ]),
    ]

    static func sticker(_ id: String) -> Sticker? {
        sets.lazy.flatMap(\.stickers).first { $0.id == id }
    }
}

/// A Spotify share link, checked: only open.spotify.com tracks, albums, playlists and episodes.
struct SpotifyLink: Equatable {
    enum Kind: String { case track, album, playlist, episode }
    let kind: Kind
    let id: String

    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https", url.host() == "open.spotify.com" else { return nil }
        // "/track/ID", or "/intl-de/track/ID".
        var parts = url.pathComponents.filter { $0 != "/" }
        if parts.first?.hasPrefix("intl-") == true { parts.removeFirst() }
        guard parts.count >= 2, let kind = Kind(rawValue: parts[0]) else { return nil }
        let id = parts[1]
        guard (10...40).contains(id.count), id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        self.kind = kind
        self.id = id
    }

    /// The tidy link that is saved.
    var url: URL { URL(string: "https://open.spotify.com/\(kind.rawValue)/\(id)")! }
    /// Spotify's own small player.
    var embedURL: URL { URL(string: "https://open.spotify.com/embed/\(kind.rawValue)/\(id)")! }
}

/// One spot on a page: a photo or video (or empty) and the note attached to it.
struct PageSlot: Codable, Equatable {
    /// Photos `localIdentifier`; "" = empty spot.
    var key: String = ""
    /// Note attached to this photo/video ("" = none, show its caption instead).
    var note: String = ""

    var isEmpty: Bool { key.isEmpty }

    /// Exactly `count` slots: extra empty ones added, or the end cut off.
    static func fitted(_ slots: [PageSlot], count: Int) -> [PageSlot] {
        var result = Array(slots.prefix(count))
        while result.count < count { result.append(PageSlot()) }
        return result
    }

    static func decode(_ json: String) -> [PageSlot] {
        guard !json.isEmpty, let data = json.data(using: .utf8) else { return [] }
        return ((try? JSONDecoder().decode([PageSlot].self, from: data)) ?? []).map {
            PageSlot(key: ScrapbookKeys.isUsable($0.key) ? $0.key : "", note: $0.note)
        }
    }

    static func encode(_ slots: [PageSlot]) -> String {
        (try? JSONEncoder().encode(slots)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// A slot's place on the page, as fractions (0-1) of the photo area, plus a little tilt in degrees.
struct SlotFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var tilt: Double = 0

    /// Kept inside the page and at least 15% wide/tall (an edited backup file can't break a page).
    var clamped: SlotFrame {
        let w = min(1, max(0.15, width.isFinite ? width : 0.5))
        let h = min(1, max(0.15, height.isFinite ? height : 0.5))
        return SlotFrame(x: min(1 - w, max(0, x.isFinite ? x : 0)), y: min(1 - h, max(0, y.isFinite ? y : 0)),
                         width: w, height: h, tilt: min(8, max(-8, tilt.isFinite ? tilt : 0)))
    }

    static func decode(_ json: String) -> [SlotFrame] {
        guard !json.isEmpty, let data = json.data(using: .utf8) else { return [] }
        let frames = (try? JSONDecoder().decode([SlotFrame].self, from: data)) ?? []
        return Array(frames.prefix(PageLayout.maxCustomSlots)).map(\.clamped)
    }

    static func encode(_ frames: [SlotFrame]) -> String {
        guard !frames.isEmpty else { return "" }
        return (try? JSONEncoder().encode(frames)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// Page layouts (Figma "Base template" / "Change page layout").
enum PageLayout: String, CaseIterable {
    case oneBig, sideBySide, fourPolaroids, photoNote, collage, custom

    static let presets: [PageLayout] = [.oneBig, .sideBySide, .fourPolaroids, .photoNote, .collage]
    static let maxCustomSlots = 6

    var name: String {
        switch self {
        case .oneBig: "One big"
        case .sideBySide: "Side by side"
        case .fourPolaroids: "Four polaroids"
        case .photoNote: "Photo + note"
        case .collage: "Collage"
        case .custom: "Your own"
        }
    }

    var detail: String {
        switch self {
        case .oneBig: "1 photo"
        case .sideBySide: "2 photos"
        case .fourPolaroids: "4 photos"
        case .photoNote: "1 photo + space to write"
        case .collage: "3 photos"
        case .custom: "Custom"
        }
    }

    /// Where the slots go. A custom layout with no frames falls back to one big photo.
    static func frames(_ layout: PageLayout, custom: [SlotFrame] = []) -> [SlotFrame] {
        switch layout {
        case .oneBig: [SlotFrame(x: 0.04, y: 0.02, width: 0.92, height: 0.8, tilt: 2)]
        case .sideBySide: [SlotFrame(x: 0, y: 0.06, width: 0.48, height: 0.62, tilt: -3),
                           SlotFrame(x: 0.52, y: 0.12, width: 0.48, height: 0.62, tilt: 3)]
        case .fourPolaroids: [SlotFrame(x: 0, y: 0, width: 0.47, height: 0.46, tilt: -3),
                              SlotFrame(x: 0.53, y: 0.02, width: 0.47, height: 0.46, tilt: 2.5),
                              SlotFrame(x: 0.02, y: 0.52, width: 0.47, height: 0.46, tilt: 2),
                              SlotFrame(x: 0.53, y: 0.54, width: 0.47, height: 0.46, tilt: -2)]
        case .photoNote: [SlotFrame(x: 0.02, y: 0.02, width: 0.66, height: 0.66, tilt: -2)]
        case .collage: [SlotFrame(x: 0, y: 0, width: 0.6, height: 0.52, tilt: -4),
                        SlotFrame(x: 0.4, y: 0.22, width: 0.6, height: 0.52, tilt: 3),
                        SlotFrame(x: 0.08, y: 0.5, width: 0.5, height: 0.46, tilt: -1)]
        case .custom: custom.isEmpty ? frames(.oneBig) : custom
        }
    }

    static func slotCount(_ layout: PageLayout, custom: [SlotFrame] = []) -> Int { frames(layout, custom: custom).count }

    /// Starting frames for "Make your own" with `count` slots: a loose grid you then drag around.
    static func customStart(count: Int) -> [SlotFrame] {
        let n = min(maxCustomSlots, max(1, count))
        let columns = n == 1 ? 1 : 2
        let rows = (n + columns - 1) / columns
        let w = columns == 1 ? 0.8 : 0.46
        let h = min(0.8, 0.96 / Double(rows) - 0.04)
        let tilts: [Double] = [-3, 2.5, 2, -2, 3, -1.5]
        return (0..<n).map { index in
            let column = index % columns, row = index / columns
            return SlotFrame(x: columns == 1 ? 0.1 : (column == 0 ? 0.02 : 0.52),
                             y: Double(row) * (h + 0.04) + 0.02, width: w, height: h, tilt: tilts[index]).clamped
        }
    }
}

/// Memory keys as stored in scrapbooks.
enum ScrapbookKeys {
    /// Not empty and on one line (a key with a line break would split in two).
    static func isUsable(_ key: String) -> Bool { !key.isEmpty && !key.contains(where: \.isNewline) }

    /// Usable keys, each once, in order.
    static func clean(_ keys: [String]) -> [String] {
        var seen = Set<String>()
        return keys.filter { isUsable($0) && seen.insert($0).inserted }
    }
}
