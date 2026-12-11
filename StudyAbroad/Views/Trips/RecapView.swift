import SwiftData
import SwiftUI

/// "Trip recap" (Figma "Recap"): a scrapbook-article preview that updates as you add to the trip:
/// cover, headline, a short intro, the route, days / legs / starred, and the featured highlight.
/// The words are built by the app from your trip (no AI, $0). The video recap comes later.
struct RecapView: View {
    let trip: Trip
    /// Opened from Highlights: "Highlights" and back both go back to it, so the two never stack up.
    var fromHighlights = false
    @Environment(MemoryStore.self) private var store
    @Query(sort: \TripLeg.order) private var allLegs: [TripLeg]
    @Query(sort: \TripHighlight.addedAt) private var allHighlights: [TripHighlight]
    @Query(sort: \ItineraryItem.start) private var allItems: [ItineraryItem]
    @State private var openingHighlights = false
    @State private var showingVideoNote = false

    private var legs: [TripLeg] { allLegs.filter { $0.tripID == trip.id } }
    private var stars: [TripHighlight] { allHighlights.filter { $0.tripID == trip.id } }

    var body: some View {
        let memories = TripMemories.memories(in: trip.span, from: store.cities.flatMap(\.memories))
        JournalPage {
            RecapContent(trip: trip, legs: legs, starredCount: stars.count,
                         memoryCount: memories.count,
                         featured: featured(memories: memories),
                         back: fromHighlights ? "Highlights" : "Trip",
                         highlights: fromHighlights ? nil : { openingHighlights = true },
                         makeVideo: { showingVideoNote = true })
        }
        .navigationDestination(isPresented: $openingHighlights) { HighlightsView(trip: trip, fromRecap: true) }
        .alert("Video recaps are coming later", isPresented: $showingVideoNote) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("For now, star your favourite moments: they'll be the first picks for the video.")
        }
    }

    /// The first thing you starred (a photo's caption, an event's name).
    private func featured(memories: [PhotoMemory]) -> String? {
        for star in stars {
            switch star.kind {
            case .memory:
                if memories.contains(where: { $0.id == star.key }) {
                    let caption = store.caption(for: star.key).split(separator: "\n").first.map(String.init) ?? ""
                    return caption.isEmpty ? "A starred moment" : caption
                }
            case .event:
                if let item = allItems.first(where: { $0.id.uuidString == star.key }) { return item.title }
            case .day:
                continue
            }
        }
        return nil
    }
}

/// Plain, app-written words for the recap.
enum RecapText {
    /// "From Melbourne to Great Ocean Road", or the trip name with one leg.
    static func headline(tripName: String, legNames: [String]) -> String {
        guard let first = legNames.first, let last = legNames.last, legNames.count > 1, first != last else {
            return tripName.isEmpty ? "A trip worth keeping" : tripName
        }
        return "From \(first) to \(last)"
    }

    /// "5 days, 2 legs and 12 memories so far." / "…and 12 memories."
    static func intro(days: Int, legs: Int, memories: Int, isFinished: Bool) -> String {
        var parts = ["\(days) day\(days == 1 ? "" : "s")"]
        if legs > 0 { parts.append("\(legs) leg\(legs == 1 ? "" : "s")") }
        parts.append("\(memories) memor\(memories == 1 ? "y" : "ies")")
        let joined = parts.count > 1
            ? parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
            : parts[0]
        return joined + (isFinished ? "." : " so far.")
    }
}

private struct RecapContent: View {
    let trip: Trip
    let legs: [TripLeg]
    let starredCount: Int
    let memoryCount: Int
    let featured: String?
    let back: String
    /// nil when opened from Highlights: the back button already goes there.
    let highlights: (() -> Void)?
    let makeVideo: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                JournalTopBar(back: back, label: "Scrapbook article") {
                    if let highlights {
                        Button("Highlights", action: highlights).buttonStyle(JournalSecondaryButtonStyle())
                    }
                }
                Text("Trip recap").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                Text("Preview · updates as you add to the journal.").foregroundStyle(palette.secondary)
                CoverPhoto(assetID: trip.coverAssetID, height: 200, span: trip.span)
                    .overlay(alignment: .top) { WashiTape().offset(x: 20, y: 10) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                let headline = RecapText.headline(tripName: trip.name, legNames: legs.map(\.name))
                if headline != trip.name { JournalLabel(trip.name).padding(.top, 6) }
                Text(headline)
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.title)
                Text(RecapText.intro(days: trip.span.days().count, legs: legs.count, memories: memoryCount,
                                     isFinished: TripStatus.of(trip.span) == .past))
                    .foregroundStyle(palette.secondary)
                if !legs.isEmpty {
                    RouteMap(legs: legs)
                        .frame(height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                HStack(spacing: 8) {
                    stat(trip.span.days().count, "Days")
                    stat(legs.count, "Legs")
                    stat(starredCount, "Starred")
                }
                if let featured {
                    HStack {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(palette.label)
                        JournalLabel("Featured")
                        Spacer()
                        Text(featured).font(.headline).foregroundStyle(palette.text).lineLimit(1)
                    }
                    .padding(.vertical, 6)
                }
                Button(action: makeVideo) {
                    Label("Make video recap", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(JournalPrimaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 6) {
            Text("\(value)").font(.system(size: 28, weight: .regular, design: .serif)).foregroundStyle(palette.title)
            JournalLabel(label)
        }
        .frame(maxWidth: .infinity, minHeight: 86)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
