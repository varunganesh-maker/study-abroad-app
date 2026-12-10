import SwiftData
import SwiftUI

/// "Scrapbooks" (from the Trips list): one Field kit card per scrapbook, and "+ New".
struct ScrapbooksView: View {
    @Query(sort: \Scrapbook.createdAt, order: .reverse) private var scrapbooks: [Scrapbook]
    @Query(sort: \ScrapbookPage.order) private var pages: [ScrapbookPage]
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
    @State private var creating = false
    @State private var opened: Scrapbook?
    @State private var deleting: Scrapbook?

    var body: some View {
        // This view sits outside JournalPage, so it reads the theme itself.
        let palette = JournalSettings.palette(themeRaw)
        JournalPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    JournalTopBar(back: "Trips", label: "The Field Journal")
                    HStack {
                        Text("Scrapbooks").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Spacer()
                        Button("+ New") { creating = true }
                            .buttonStyle(JournalPrimaryButtonStyle())
                            .accessibilityIdentifier("newScrapbook")
                    }
                    Text("A notebook for any stretch of time: photos, videos and notes, a page at a time.")
                        .foregroundStyle(palette.secondary)
                    if scrapbooks.isEmpty {
                        Text("No scrapbooks yet. Start one from a trip, from some dates, or blank.")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondary)
                            .padding(.vertical, 24)
                    }
                    ForEach(scrapbooks) { book in
                        ScrapbookCard(scrapbook: book, pages: pages.filter { $0.scrapbookID == book.id })
                            .onTapGesture { opened = book }
                            .contextMenu {
                                Button("Delete scrapbook", systemImage: "trash", role: .destructive) { deleting = book }
                            }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Delete scrapbook") { deleting = book }
                    }
                    if !scrapbooks.isEmpty {
                        Text("Touch and hold a scrapbook to delete it.")
                            .font(.footnote)
                            .foregroundStyle(palette.secondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .navigationDestination(item: $opened) { book in
            ScrapbookView(scrapbook: book)
        }
        .sheet(isPresented: $creating) {
            NewScrapbookView { opened = $0 }
        }
        .confirmationDialog("Delete this scrapbook?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete scrapbook", role: .destructive) {
                if let deleting { ScrapbookMaker.delete(deleting, context: context) }
                deleting = nil
            }
        } message: {
            Text("Its pages go, but every photo, video and note stays in the app and in Photos.")
        }
    }
}

/// Field kit "Card": cover photo with a strip of tape, serif title, "Dates · N pages".
struct ScrapbookCard: View {
    let scrapbook: Scrapbook
    let pages: [ScrapbookPage]
    @Environment(MemoryStore.self) private var store
    @Environment(\.journal) private var palette

    private var cover: PhotoMemory? {
        let byKey = ScrapbookMemories.byKey(store)
        return pages.lazy.flatMap(\.memoryKeys).compactMap { byKey[$0] }.first { !$0.isNote }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let cover {
                    AssetThumbnail(memory: cover, width: 350, height: 170)
                } else {
                    palette.inner.overlay(Image(systemName: "book.closed").font(.largeTitle).foregroundStyle(palette.secondary))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 170)
            .clipped()
            .overlay(alignment: .top) { WashiTape().offset(x: -20, y: 6) }
            VStack(alignment: .leading, spacing: 4) {
                Text(scrapbook.title.isEmpty ? "Untitled scrapbook" : scrapbook.title)
                    .font(JournalFont.cardTitle)
                    .foregroundStyle(palette.title)
                    .lineLimit(2)
                Text([scrapbook.period.map { TripText.dates($0) } ?? "Blank",
                      "\(pages.count) page\(pages.count == 1 ? "" : "s")"].joined(separator: " · "))
                    .foregroundStyle(palette.secondary)
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "New scrapbook": from a trip, from some dates, or blank. Trips and dates get a first draft made
/// from your memories in that time; you can change everything after.
struct NewScrapbookView: View {
    let created: (Scrapbook) -> Void
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @Query private var highlights: [TripHighlight]
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var source: Source = .dates
    @State private var tripID: UUID?
    @State private var start = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
    @State private var end = Date.now

    enum Source: String, CaseIterable {
        case trip = "From a trip", dates = "Pick dates", blank = "Blank"
    }

    private var trip: Trip? { trips.first { $0.id == tripID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Start from", selection: $source) {
                        ForEach(Source.allCases.filter { $0 != .trip || !trips.isEmpty }, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Name") {
                    TextField(trip?.name ?? "e.g. First week in Sydney", text: $title)
                        .accessibilityIdentifier("scrapbookTitleField")
                }
                switch source {
                case .trip:
                    Section("Trip") {
                        Picker("Trip", selection: $tripID) {
                            ForEach(trips) { Text($0.name.isEmpty ? "Untitled trip" : $0.name).tag(Optional($0.id)) }
                        }
                        if let trip { Text(TripText.dates(trip.span)).foregroundStyle(.secondary) }
                    }
                case .dates:
                    Section("Dates") {
                        DatePicker("From", selection: $start, displayedComponents: .date)
                        DatePicker("To", selection: $end, in: start..., displayedComponents: .date)
                    }
                case .blank:
                    EmptyView()
                }
                Section {
                    Text(footer).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("New scrapbook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create)
                        .bold()
                        .disabled(source == .trip && trip == nil)
                        .accessibilityIdentifier("createScrapbook")
                }
            }
            .onAppear { if tripID == nil { tripID = trips.first?.id } }
        }
        .lightSheet()
    }

    private var footer: String {
        switch source {
        case .blank: "Starts with an empty cover. Add pages and pick photos yourself."
        default: "Makes a first draft: a cover, then pages for each day (up to \(ScrapbookDrafter.perDay) memories a day, starred and captioned ones first). Change anything after."
        }
    }

    private func create() {
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let book: Scrapbook
        switch source {
        case .trip:
            guard let trip else { return }
            book = ScrapbookMaker.create(title: typed.isEmpty ? trip.name : typed, period: trip.span, tripID: trip.id,
                                         memories: store.cities.flatMap(\.memories),
                                         starred: Set(highlights.filter { $0.tripID == trip.id && $0.kind == .memory }.map(\.key)),
                                         captioned: ScrapbookMemories.captioned(store), into: context)
        case .dates:
            book = ScrapbookMaker.create(title: typed, period: TripSpan(start: start, end: max(start, end)),
                                         memories: store.cities.flatMap(\.memories),
                                         captioned: ScrapbookMemories.captioned(store), into: context)
        case .blank:
            book = ScrapbookMaker.create(title: typed, period: nil, memories: [], into: context)
        }
        dismiss()
        created(book)
    }
}

/// The trip page's "Scrapbook" row: opens the trip's scrapbook, or offers to draft one.
struct TripScrapbookView: View {
    let trip: Trip
    @Query(sort: \Scrapbook.createdAt) private var scrapbooks: [Scrapbook]
    @Query private var highlights: [TripHighlight]
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context

    var body: some View {
        if let book = scrapbooks.first(where: { $0.tripID == trip.id.uuidString }) {
            ScrapbookView(scrapbook: book, back: "Trip")
        } else {
            JournalPage {
                EmptyTripScrapbook(trip: trip, draft: draft)
            }
        }
    }

    private func draft() {
        ScrapbookMaker.create(title: trip.name, period: trip.span, tripID: trip.id,
                              memories: store.cities.flatMap(\.memories),
                              starred: Set(highlights.filter { $0.tripID == trip.id && $0.kind == .memory }.map(\.key)),
                              captioned: ScrapbookMemories.captioned(store), into: context)
    }
}

private struct EmptyTripScrapbook: View {
    let trip: Trip
    let draft: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            JournalTopBar(back: "Trip", label: "Scrapbook")
            Text("Scrapbook").font(JournalFont.pageTitle).foregroundStyle(palette.title)
            Text("Draft a notebook from \(TripText.dates(trip.span)): a cover, then a page or two for each day, starred and captioned moments first.")
                .foregroundStyle(palette.secondary)
            Button("Draft scrapbook", action: draft)
                .buttonStyle(JournalPrimaryButtonStyle())
                .accessibilityIdentifier("draftTripScrapbook")
            Spacer()
        }
        .padding(.horizontal, 20)
    }
}
