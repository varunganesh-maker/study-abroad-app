import SwiftData
import SwiftUI

/// One trip (Figma "Trip page · Live / Light / Photo only / Map only"): cover, live status, name,
/// and the four parts of a trip: Itinerary, Moments, Highlights, Recap.
struct TripPageView: View {
    @Bindable var trip: Trip
    @Query(sort: \Trip.startDate) private var allTrips: [Trip]
    @Query(sort: \TripLeg.order) private var allLegs: [TripLeg]
    @Query private var allHighlights: [TripHighlight]
    @Query private var allEvents: [ItineraryItem]
    @State private var showingSettings = false

    private var legs: [TripLeg] { allLegs.filter { $0.tripID == trip.id } }

    var body: some View {
        JournalPage {
            TripPageContent(trip: trip, legs: legs,
                            number: (allTrips.firstIndex { $0.id == trip.id } ?? 0) + 1,
                            highlightCount: allHighlights.filter { $0.tripID == trip.id }.count,
                            eventCount: allEvents.filter { $0.tripID == trip.id }.count,
                            settings: { showingSettings = true })
        }
        .sheet(isPresented: $showingSettings) {
            JournalSettingsView()
        }
    }
}

private struct TripPageContent: View {
    @Bindable var trip: Trip
    let legs: [TripLeg]
    let number: Int
    let highlightCount: Int
    let eventCount: Int
    let settings: () -> Void
    @Environment(\.journal) private var palette

    private var status: TripStatus { TripStatus.of(trip.span) }

    private var statusLine: String {
        switch status {
        case .current: "Live  /  \(TripText.dayOf(trip.span))"
        case .upcoming: "Upcoming"
        case .past: "Completed"
        }
    }

    private var mapCaption: String {
        let regions = Set(legs.map(\.region).filter { !$0.isEmpty })
        let code = legs.first?.countryCode ?? ""
        let place = regions.count == 1 ? regions.first! : (legs.first?.country ?? "")
        return [place, code].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                JournalTopBar(back: "Trips", label: String(format: "Trip no. %02d", number)) {
                    JournalGearButton(action: settings)
                }
                header
                section("Itinerary", icon: "list.bullet.rectangle",
                        detail: "\(trip.span.days().count) days · plans & logs") {
                    ItineraryView(trip: trip)
                }
                section("Moments", icon: "book.pages",
                        detail: legs.isEmpty ? "Photos, video & notes"
                            : "\(legs.count) leg\(legs.count == 1 ? "" : "s") · photos, video & notes") {
                    MomentsView(trip: trip)
                }
                section("Highlights", icon: "star.fill",
                        detail: "\(highlightCount) starred keepsake\(highlightCount == 1 ? "" : "s")") {
                    HighlightsView(trip: trip)
                }
                section("Recap", icon: "arrow.up.right", detail: "Preview your scrapbook article") {
                    RecapView(trip: trip)
                }
                section("Scrapbook", icon: "book.closed.fill", detail: "A notebook of this trip, page by page") {
                    TripScrapbookView(trip: trip)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            TripCoverView(style: trip.coverStyle, coverAssetID: trip.coverAssetID, legs: legs,
                          height: 260, mapCaption: mapCaption, span: trip.span)
                .overlay(alignment: .topLeading) { WashiTape().padding(.leading, 40).padding(.top, 20) }
                .overlay(alignment: .bottomLeading) {
                    NavigationLink {
                        TripCoverOptionsView(trip: trip, legs: legs)
                    } label: {
                        Text("Cover options")
                    }
                    .buttonStyle(CoverOptionsButtonStyle())
                    .padding(16)
                }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if status == .current { Circle().fill(palette.label).frame(width: 9, height: 9) }
                    JournalLabel(statusLine)
                }
                Text(trip.name.isEmpty ? "Untitled trip" : trip.name)
                    .font(.system(size: 36, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.title)
                    .fixedSize(horizontal: false, vertical: true)
                Text(TripCard.subtitle(trip: trip, legs: legs)).foregroundStyle(palette.secondary)
                if !trip.companions.isEmpty {
                    Text("With \(trip.companions.formatted(.list(type: .and)))")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                }
            }
            .padding(20)
        }
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func section<Destination: View>(_ title: String, icon: String, detail: String,
                                            @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 16) {
                Image(systemName: icon).foregroundStyle(palette.label).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold)).foregroundStyle(palette.text)
                    Text(detail).font(.subheadline).foregroundStyle(palette.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(palette.label)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 64)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// "Cover options" sits on the photo, so it's always dark card + light text in both themes.
private struct CoverOptionsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Color(hex: 0xF4EBDA))
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Color(hex: 0x1C2A38), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
