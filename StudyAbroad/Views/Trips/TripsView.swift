import SwiftData
import SwiftUI

/// The Trips tab (Figma "Trips list · Current / Upcoming / Past / Light"): "+ New trip" at the top,
/// Current / Upcoming / Past, one cover card per trip. Opens straight to the live trip if there is one.
struct TripsView: View {
    @Query(sort: \Trip.startDate) private var trips: [Trip]
    @Query(sort: \TripLeg.order) private var legs: [TripLeg]
    @State private var tab: TripStatus = .current
    @State private var path: [UUID] = []
    @State private var openedLiveTrip = false
    @State private var creating = false
    @State private var showingSettings = false

    var body: some View {
        NavigationStack(path: $path) {
            JournalPage {
                ListContent(trips: trips, legs: legs, tab: $tab,
                            newTrip: { creating = true }, settings: { showingSettings = true },
                            open: { path.append($0.id) })
            }
            .navigationDestination(for: UUID.self) { id in
                if let trip = trips.first(where: { $0.id == id }) {
                    TripPageView(trip: trip)
                }
            }
        }
        .fullScreenCover(isPresented: $creating) {
            NewTripView { trip in
                tab = TripStatus.of(trip.span)
                path = [trip.id]
            }
        }
        .sheet(isPresented: $showingSettings) {
            JournalSettingsView()
        }
        // Push the live trip a moment after the tab appears: pushing during the first appearance left
        // the trip page's back and gear buttons dead.
        .task {
            try? await Task.sleep(for: .milliseconds(150))
            openLiveTripOnce()
        }
    }

    /// The tab opens on the live trip the first time it's shown.
    private func openLiveTripOnce() {
        guard !openedLiveTrip else { return }
        openedLiveTrip = true
        if let live = trips.first(where: { TripStatus.of($0.span) == .current }) {
            path = [live.id]
        } else if !trips.contains(where: { TripStatus.of($0.span) == .current }),
                  trips.contains(where: { TripStatus.of($0.span) == .upcoming }) {
            tab = .upcoming
        }
    }
}

private struct ListContent: View {
    let trips: [Trip]
    let legs: [TripLeg]
    @Binding var tab: TripStatus
    let newTrip: () -> Void
    let settings: () -> Void
    let open: (Trip) -> Void
    @Environment(\.journal) private var palette

    private var shown: [Trip] {
        let matching = trips.filter { TripStatus.of($0.span) == tab }
        return tab == .past ? matching.reversed() : matching
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    JournalLabel("The Field Journal").lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    NavigationLink {
                        ScrapbooksView()
                    } label: {
                        Label("Scrapbooks", systemImage: "book.closed.fill")
                    }
                    .buttonStyle(JournalSecondaryButtonStyle())
                    .accessibilityIdentifier("scrapbooks")
                    .fixedSize()
                    JournalGearButton(action: settings)
                }
                HStack(alignment: .center) {
                    Text("Trips").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                    Spacer()
                    Button("+ New trip", action: newTrip)
                        .buttonStyle(JournalPrimaryButtonStyle())
                        .accessibilityIdentifier("newTrip")
                }
                JournalSegmented(selection: $tab)
                HStack {
                    JournalLabel(tab.sectionLabel)
                    Spacer()
                    JournalLabel(shown.isEmpty ? "No trips yet" : String(format: "%02d trip%@", shown.count, shown.count == 1 ? "" : "s"),
                                 color: palette.secondary)
                }
                if shown.isEmpty {
                    Text(tab.emptyText)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                        .padding(.vertical, 24)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, trip in
                    TripCard(trip: trip, legs: legs.filter { $0.tripID == trip.id },
                             tag: tab.tag(first: index == 0), action: { open(trip) })
                }
                Text(tab.handwriting)
                    .font(JournalFont.handwriting)
                    .foregroundStyle(palette.label)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}

/// The Current / Upcoming / Past switch, styled like the Figma (gold pill on a dark card).
struct JournalSegmented: View {
    @Binding var selection: TripStatus
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TripStatus.allCases, id: \.self) { status in
                let isOn = status == selection
                Button {
                    selection = status
                } label: {
                    Text(status.label)
                        .font(.headline)
                        .foregroundStyle(isOn ? palette.onAccent : palette.text)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(isOn ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// One trip on the list: cover photo with washi tape and a tag, the name, dates and area, and a button.
struct TripCard: View {
    let trip: Trip
    let legs: [TripLeg]
    let tag: (text: String, dot: Bool)?
    let action: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TripCoverView(style: trip.coverStyle == .map ? .map : .photo, coverAssetID: trip.coverAssetID,
                          legs: legs, height: 230, span: trip.span)
                .overlay(alignment: .top) { WashiTape().offset(x: -30, y: 8) }
                .overlay(alignment: .bottomLeading) {
                    if let tag { CoverTag(text: tag.text, dot: tag.dot).padding(16) }
                }
            VStack(alignment: .leading, spacing: 10) {
                Text(trip.name.isEmpty ? "Untitled trip" : trip.name)
                    .font(JournalFont.cardTitle)
                    .foregroundStyle(palette.title)
                    .fixedSize(horizontal: false, vertical: true)
                Text(TripCard.subtitle(trip: trip, legs: legs))
                    .foregroundStyle(palette.secondary)
                Button(action: action) {
                    HStack(spacing: 8) {
                        Text(TripStatus.of(trip.span).openLabel)
                        Image(systemName: "arrow.right").font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(JournalSecondaryButtonStyle(fill: .inner))
                .padding(.top, 4)
            }
            .padding(18)
        }
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }

    static func subtitle(trip: Trip, legs: [TripLeg]) -> String {
        let area = TripText.area(regions: legs.map(\.region), countries: legs.map(\.country))
        return [TripText.dates(trip.span), area].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension TripStatus {
    var sectionLabel: String {
        switch self {
        case .current: "On the road"
        case .upcoming: "On the horizon"
        case .past: "From the archive"
        }
    }

    var handwriting: String {
        switch self {
        case .current: "the good stuff is in the detours"
        case .upcoming: "somewhere new awaits"
        case .past: "good days, kept close"
        }
    }

    var openLabel: String {
        switch self {
        case .current: "Open live trip"
        case .upcoming: "View plans"
        case .past: "Read journal"
        }
    }

    var emptyText: String {
        switch self {
        case .current: "No trip right now. Tap + New trip to start one."
        case .upcoming: "Nothing planned yet."
        case .past: "Finished trips end up here."
        }
    }

    /// The tag on the first card ("● LIVE TRIP", "UP NEXT", "COMPLETED").
    func tag(first: Bool) -> (text: String, dot: Bool)? {
        switch self {
        case .current: return ("Live trip", true)
        case .upcoming: return first ? ("Up next", false) : nil
        case .past: return ("Completed", false)
        }
    }
}
