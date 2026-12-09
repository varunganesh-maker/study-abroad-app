import CoreLocation
import Foundation

/// Gathers a trip's memories from the map (no copies: the same PhotoMemory pointers) and sorts them
/// into the trip's legs by date (and place, on travel days).
enum TripMemories {
    struct Chapter: Identifiable {
        var legIndex: Int
        var memories: [PhotoMemory]
        var id: Int { legIndex }
    }

    /// Every memory taken during the trip's days, oldest first.
    static func memories(in span: TripSpan, from all: [PhotoMemory], calendar: Calendar = .current) -> [PhotoMemory] {
        all.filter { memory in
            guard let date = memory.takenAt else { return false }
            return span.contains(date, calendar: calendar)
        }
        .sorted { ($0.takenAt ?? .distantPast) < ($1.takenAt ?? .distantPast) }
    }

    /// One chapter per leg, in leg order (legs with no memories yet still get an empty chapter).
    /// With no legs at all, everything goes in one chapter with index -1.
    static func chapters(_ memories: [PhotoMemory], legs: [TripSorter.Leg], calendar: Calendar = .current) -> [Chapter] {
        guard !legs.isEmpty else { return memories.isEmpty ? [] : [Chapter(legIndex: -1, memories: memories)] }
        var byLeg: [Int: [PhotoMemory]] = [:]
        for memory in memories {
            guard let date = memory.takenAt,
                  let index = TripSorter.legIndex(date: date, coordinate: memory.coordinate, legs: legs, calendar: calendar)
            else { continue }
            byLeg[index, default: []].append(memory)
        }
        return legs.map { Chapter(legIndex: $0.index, memories: byLeg[$0.index] ?? []) }
    }
}
