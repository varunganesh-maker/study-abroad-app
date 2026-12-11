import SwiftData
import SwiftUI

/// "Highlights" (Figma, page "Trips"): everything you starred on a trip, with All / Events / Days /
/// Photos / Notes filters. Tap a star to un-star.
struct HighlightsView: View {
    let trip: Trip
    /// Opened from Recap: "Recap" and back both go back to it, so the two never stack up.
    var fromRecap = false
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \TripHighlight.addedAt) private var allHighlights: [TripHighlight]
    @Query(sort: \ItineraryItem.start) private var allItems: [ItineraryItem]
    @Query(sort: \TripLeg.order) private var allLegs: [TripLeg]
    @State private var filter: HighlightFilter = .all
    @State private var openingRecap = false

    var body: some View {
        JournalPage {
            HighlightsContent(entries: entries, filter: $filter, back: fromRecap ? "Recap" : "Trip",
                              recap: fromRecap ? nil : { openingRecap = true }, unstar: unstar)
        }
        .navigationDestination(isPresented: $openingRecap) { RecapView(trip: trip, fromHighlights: true) }
    }

    private var entries: [HighlightEntry] {
        HighlightEntry.build(trip: trip, highlights: allHighlights.filter { $0.tripID == trip.id },
                             items: allItems.filter { $0.tripID == trip.id },
                             legs: allLegs.filter { $0.tripID == trip.id },
                             memories: TripMemories.memories(in: trip.span, from: store.cities.flatMap(\.memories)),
                             caption: { store.caption(for: $0) })
    }

    private func unstar(_ entry: HighlightEntry) {
        context.delete(entry.highlight)
        try? context.save()
    }
}

enum HighlightFilter: String, CaseIterable {
    case all = "All", events = "Events", days = "Days", photos = "Photos", notes = "Notes"
}

/// One row on Highlights, worked out from what was starred.
struct HighlightEntry: Identifiable {
    enum Kind { case event, day, photo, note }

    let highlight: TripHighlight
    let kind: Kind
    let title: String
    let subtitle: String
    var memory: PhotoMemory?

    var id: PersistentIdentifier { highlight.persistentModelID }

    func matches(_ filter: HighlightFilter) -> Bool {
        switch filter {
        case .all: true
        case .events: kind == .event
        case .days: kind == .day
        case .photos: kind == .photo
        case .notes: kind == .note
        }
    }

    static func build(trip: Trip, highlights: [TripHighlight], items: [ItineraryItem], legs: [TripLeg],
                      memories: [PhotoMemory], caption: (String) -> String) -> [HighlightEntry] {
        let shortDate = Date.FormatStyle.dateTime.month(.abbreviated).day()
        let time = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        let days = trip.span.days()
        return highlights.compactMap { star -> HighlightEntry? in
            switch star.kind {
            case .event:
                guard let item = items.first(where: { $0.id.uuidString == star.key }) else { return nil }
                return HighlightEntry(highlight: star, kind: .event, title: item.title,
                                      subtitle: "\(item.start.formatted(shortDate)) · \(item.start.formatted(time))–\(item.end.formatted(time))")
            case .day:
                guard let day = days.first(where: { ItineraryView.dayKey($0) == star.key }) else { return nil }
                let number = (days.firstIndex(of: day) ?? 0) + 1
                let legName = legs.first { $0.span.contains(day) }?.name ?? ""
                let ordinal = number == 1 ? "First day" : "Day \(number)"
                let entriesThatDay = items.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.count
                    + memories.filter { $0.takenAt.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }.count
                return HighlightEntry(highlight: star, kind: .day,
                                      title: legName.isEmpty ? ordinal : "\(ordinal) in \(legName)",
                                      subtitle: "\(day.formatted(shortDate)) · \(entriesThatDay) entr\(entriesThatDay == 1 ? "y" : "ies")")
            case .memory:
                guard let memory = memories.first(where: { $0.id == star.key }) else { return nil }
                let text = caption(memory.id).split(separator: "\n").first.map(String.init) ?? ""
                let legName = legs.first { leg in memory.takenAt.map { leg.span.contains($0) } ?? false }?.name ?? ""
                let date = memory.takenAt?.formatted(shortDate) ?? ""
                if memory.isNote {
                    return HighlightEntry(highlight: star, kind: .note, title: text.isEmpty ? "Voice note" : text,
                                          subtitle: [date, legName].filter { !$0.isEmpty }.joined(separator: " · "), memory: memory)
                }
                return HighlightEntry(highlight: star, kind: .photo,
                                      title: text.isEmpty ? (memory.isVideo ? "Video" : "Photo") : text,
                                      subtitle: [date, legName].filter { !$0.isEmpty }.joined(separator: " · "), memory: memory)
            }
        }
    }
}

private struct HighlightsContent: View {
    let entries: [HighlightEntry]
    @Binding var filter: HighlightFilter
    let back: String
    /// nil when opened from Recap: the back button already goes there.
    let recap: (() -> Void)?
    let unstar: (HighlightEntry) -> Void
    @Environment(\.journal) private var palette

    private var shown: [HighlightEntry] { entries.filter { $0.matches(filter) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                JournalTopBar(back: back, label: "Keepsake index") {
                    if let recap {
                        Button("Recap", action: recap).buttonStyle(JournalSecondaryButtonStyle())
                    }
                }
                Text("Highlights").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                Text("Everything you starred, in one place.").foregroundStyle(palette.secondary)
                filters
                if shown.isEmpty {
                    Text("Tap ☆ on a moment, an itinerary event or a day to keep it here.")
                        .font(.subheadline).foregroundStyle(palette.secondary).padding(.vertical, 16)
                }
                ForEach(shown) { entry in
                    row(entry)
                }
                Text("little things worth keeping")
                    .font(JournalFont.handwriting)
                    .foregroundStyle(palette.label)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(HighlightFilter.allCases, id: \.self) { option in
                    let isOn = option == filter
                    Button { filter = option } label: {
                        Text(option.rawValue)
                            .font(.headline)
                            .foregroundStyle(isOn ? palette.onAccent : palette.text)
                            .padding(.horizontal, 16)
                            .frame(minWidth: 64, minHeight: 50)
                            .background(isOn ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(4)
        }
        .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Notes sit on a light paper card (dark text); everything else on the journal card.
    private func row(_ entry: HighlightEntry) -> some View {
        let isNote = entry.kind == .note
        let background = isNote ? Color(hex: 0xE3CFAA) : palette.card
        let titleColor = isNote ? Color(hex: 0x2B2620) : palette.title
        let subColor = isNote ? Color(hex: 0x4A3D30) : palette.secondary
        let labelColor = isNote ? Color(hex: 0x633C18) : palette.label
        return HStack(spacing: 14) {
            if entry.kind == .photo, let memory = entry.memory {
                AssetThumbnail(memory: memory, width: 80, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                JournalLabel(kindLabel(entry.kind), color: labelColor)
                Text(entry.title).font(.system(size: 21, weight: .semibold, design: .serif)).foregroundStyle(titleColor).lineLimit(2)
                Text(entry.subtitle).font(.subheadline).foregroundStyle(subColor)
            }
            Spacer(minLength: 0)
            Button { unstar(entry) } label: {
                Image(systemName: "star.fill")
                    .foregroundStyle(labelColor)
                    .frame(width: 56, height: 56)
                    .background(isNote ? Color(hex: 0xD7BC8C) : palette.inner, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove from highlights")
        }
        .padding(14)
        .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func kindLabel(_ kind: HighlightEntry.Kind) -> String {
        switch kind {
        case .event: "Event"
        case .day: "Day"
        case .photo: "Photo"
        case .note: "Note"
        }
    }
}
