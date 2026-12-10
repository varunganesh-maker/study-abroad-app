import CoreLocation
import Foundation

/// A run of whole days, first and last day included (times of day are ignored).
struct TripSpan: Equatable {
    var start: Date
    var end: Date

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let first = calendar.startOfDay(for: start)
        guard let afterLast = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(start, end)))
        else { return false }
        return date >= first && date < afterLast
    }

    /// Every day of the span, as the start of each day.
    func days(calendar: Calendar = .current) -> [Date] {
        var days: [Date] = []
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: max(start, end))
        while day <= last, days.count < 366 {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }
}

/// The Current / Upcoming / Past tabs on the Trips list.
enum TripStatus: String, CaseIterable {
    case current, upcoming, past

    var label: String {
        switch self {
        case .current: "Current"
        case .upcoming: "Upcoming"
        case .past: "Past"
        }
    }

    static func of(_ span: TripSpan, now: Date = .now, calendar: Calendar = .current) -> TripStatus {
        if span.contains(now, calendar: calendar) { return .current }
        return calendar.startOfDay(for: span.start) > now ? .upcoming : .past
    }
}

/// Whether a day of the itinerary shows plans (a future day) or a log with photos (today or earlier).
enum ItineraryMode: Equatable {
    case plan, log

    static func of(day: Date, now: Date = .now, calendar: Calendar = .current) -> ItineraryMode {
        calendar.startOfDay(for: day) > calendar.startOfDay(for: now) ? .plan : .log
    }
}

/// Which trip and leg a memory belongs to. Nothing is stored: it's worked out from dates,
/// so photos sort themselves into trips (and legs) as soon as the trip exists.
enum TripSorter {
    struct Leg: Equatable {
        var index: Int
        var span: TripSpan
        var coordinate: CLLocationCoordinate2D

        static func == (a: Leg, b: Leg) -> Bool {
            a.index == b.index && a.span == b.span
                && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
        }
    }

    /// The leg a memory taken at `date` (and `coordinate`, if known) belongs to.
    /// On a travel day two legs overlap: the closer one wins. If no leg covers the day,
    /// the closest leg in time is used, so nothing inside the trip goes missing.
    static func legIndex(date: Date, coordinate: CLLocationCoordinate2D?, legs: [Leg],
                         calendar: Calendar = .current) -> Int? {
        guard !legs.isEmpty else { return nil }
        let covering = legs.filter { $0.span.contains(date, calendar: calendar) }
        if covering.count == 1 { return covering[0].index }
        if covering.count > 1 {
            guard let coordinate else { return covering.last?.index }
            return covering.min { distance($0.coordinate, coordinate) < distance($1.coordinate, coordinate) }?.index
        }
        return legs.min { gap(date, $0.span, calendar) < gap(date, $1.span, calendar) }?.index
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private static func gap(_ date: Date, _ span: TripSpan, _ calendar: Calendar) -> TimeInterval {
        let first = calendar.startOfDay(for: span.start)
        let afterLast = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: span.end)) ?? span.end
        if date < first { return first.timeIntervalSince(date) }
        if date >= afterLast { return date.timeIntervalSince(afterLast) }
        return 0
    }
}

/// Lays out the itinerary's 24-hour day: midnight at the top, 11 PM at the bottom
/// (Varun's change, Dec 8: every itinerary state shows all 24 hours).
struct DayGrid {
    /// Points per hour.
    var hourHeight: Double = 56
    /// Short events still get a block you can read and tap.
    var minimumMinutes: Double = 30

    var totalHeight: Double { hourHeight * 24 }

    struct Block: Equatable {
        var y: Double
        var height: Double
        /// Side-by-side position when events overlap.
        var column: Int
        var columns: Int
    }

    /// The vertical position of a time on `day`, clamped to that day.
    func y(for date: Date, on day: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: day)
        let minutes = date.timeIntervalSince(start) / 60
        return min(max(minutes, 0), 24 * 60) / 60 * hourHeight
    }

    /// Blocks for events on `day`, in the same order as `events`. Parts of an event that spill
    /// into the day before or after are cut off at midnight.
    func layout(_ events: [(start: Date, end: Date)], on day: Date, calendar: Calendar = .current) -> [Block] {
        let minHeight = minimumMinutes / 60 * hourHeight
        var blocks = events.map { event -> Block in
            let top = y(for: event.start, on: day, calendar: calendar)
            let bottom = max(y(for: event.end, on: day, calendar: calendar), top + minHeight)
            let clampedTop = min(top, totalHeight - minHeight)
            return Block(y: clampedTop, height: min(bottom, totalHeight) - clampedTop, column: 0, columns: 1)
        }
        // Overlapping events share the width: greedy columns within each group of overlaps.
        let order = blocks.indices.sorted { blocks[$0].y < blocks[$1].y }
        var group: [Int] = []
        var groupBottom = -Double.infinity
        var columnBottoms: [Double] = []
        func closeGroup() {
            for index in group { blocks[index].columns = max(columnBottoms.count, 1) }
            group = []
            columnBottoms = []
        }
        for index in order {
            let block = blocks[index]
            if block.y >= groupBottom { closeGroup() }
            if let free = columnBottoms.firstIndex(where: { $0 <= block.y }) {
                blocks[index].column = free
                columnBottoms[free] = block.y + block.height
            } else {
                blocks[index].column = columnBottoms.count
                columnBottoms.append(block.y + block.height)
            }
            group.append(index)
            groupBottom = max(groupBottom, block.y + block.height)
        }
        closeGroup()
        return blocks
    }

    /// The time for a tap at `y` on `day`, snapped to 15 minutes.
    func time(atY y: Double, on day: Date, calendar: Calendar = .current) -> Date {
        let minutes = (min(max(y, 0), totalHeight) / hourHeight * 60 / 15).rounded(.down) * 15
        return calendar.startOfDay(for: day).addingTimeInterval(min(minutes, 24 * 60 - 15) * 60)
    }
}

/// Turns what you type in "Add plan" ("9", "9:30", "930", "9:30pm", "21:30") into a time on a day.
enum PlanTimeParser {
    static func parse(_ text: String, on day: Date, calendar: Calendar = .current) -> Date? {
        var raw = text.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: ":")
        var isPM: Bool?
        for (suffix, pm) in [("pm", true), ("am", false), ("p", true), ("a", false)] where raw.hasSuffix(suffix) {
            raw.removeLast(suffix.count)
            isPM = pm
            break
        }
        var hour: Int
        var minute = 0
        if raw.contains(":") {
            let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), parts[1].count == 2 else { return nil }
            hour = h
            minute = m
        } else if let number = Int(raw), !raw.isEmpty {
            if raw.count <= 2 { hour = number } else if raw.count <= 4 { hour = number / 100; minute = number % 100 } else { return nil }
        } else {
            return nil
        }
        if let isPM {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (isPM ? 12 : 0)
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: day))
    }
}

/// When to show the "Start a trip?" card on Memories: you're in a city you've only just arrived in
/// (its first memory is from the last 3 days, or it has none yet), no trip covers today, and you
/// haven't already said "Not now" to this city.
enum TripSuggestion {
    static let newCityDays = 3

    static func shouldSuggest(city: String?, firstMemoryInCity: Date?, trips: [TripSpan], dismissedCities: Set<String>,
                              now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let city, !city.isEmpty else { return false }
        if dismissedCities.contains(city.lowercased()) { return false }
        if let first = firstMemoryInCity,
           let cutoff = calendar.date(byAdding: .day, value: -newCityDays, to: now), first < cutoff { return false }
        return !trips.contains { $0.contains(now, calendar: calendar) }
    }
}

/// Words shown on trip cards: "Feb 14–18", "Victoria, Australia", "Day 2 of 5".
enum TripText {
    /// "Feb 14–18", "Feb 28 – Mar 3", "Dec 30, 2026 – Jan 2, 2027".
    static func dates(_ span: TripSpan, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let start = calendar.startOfDay(for: span.start), end = calendar.startOfDay(for: max(span.start, span.end))
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: end)
        let sameMonth = sameYear && calendar.component(.month, from: start) == calendar.component(.month, from: end)
        func format(_ date: Date, _ template: String) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        if start == end { return format(start, "MMMd") }
        if sameMonth { return "\(format(start, "MMMd"))–\(calendar.component(.day, from: end))" }
        if sameYear { return "\(format(start, "MMMd")) – \(format(end, "MMMd"))" }
        return "\(format(start, "yMMMd")) – \(format(end, "yMMMd"))"
    }

    /// "Victoria, Australia" when every leg is in one region, else just the country,
    /// else the countries joined ("Australia & New Zealand").
    static func area(regions: [String], countries: [String]) -> String {
        let regionSet = Array(NSOrderedSet(array: regions.filter { !$0.isEmpty })) as? [String] ?? []
        let countrySet = Array(NSOrderedSet(array: countries.filter { !$0.isEmpty })) as? [String] ?? []
        if countrySet.count > 1 { return countrySet.joined(separator: " & ") }
        let country = countrySet.first ?? ""
        if regionSet.count == 1 { return [regionSet[0], country].filter { !$0.isEmpty }.joined(separator: ", ") }
        return country
    }

    /// "Day 2 of 5" for a live trip.
    static func dayOf(_ span: TripSpan, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = span.days(calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let index = (days.firstIndex(of: today) ?? 0) + 1
        return "Day \(index) of \(days.count)"
    }
}

extension PlanTimeParser {
    /// "14:00 – 16:00", "2pm-4pm", "9 to 11", or just "9:30" (lasts an hour).
    static func parseRange(_ text: String, on day: Date, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: " to ", with: "-")
        let parts = normalized.split(separator: "-", omittingEmptySubsequences: true).map(String.init)
        guard (1...2).contains(parts.count), var start = parse(parts[0], on: day, calendar: calendar) else { return nil }
        guard parts.count == 2 else { return (start, start.addingTimeInterval(3600)) }
        guard var end = parse(parts[1], on: day, calendar: calendar) else { return nil }
        // "2-4pm": the first time takes the second one's pm.
        if parts[1].contains("p"), !parts[0].contains("a"), !parts[0].contains("p"),
           let hour = Int(parts[0].trimmingCharacters(in: .whitespaces)), (1...11).contains(hour),
           let pm = calendar.date(byAdding: .hour, value: 12, to: start), pm < end {
            start = pm
        }
        // Past midnight ("22:00-01:00") ends at the end of the day: the grid shows one day.
        if end <= start {
            end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) ?? start.addingTimeInterval(3600)
        }
        return (start, end)
    }
}
