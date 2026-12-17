import SwiftData
import SwiftUI

/// Figma "01 · Scrapbooks": "+ New scrapbook", then your books (the first as a big cover card, the
/// rest as polaroid rows). Touch and hold a book to delete it.
struct ScrapbooksView: View {
    @Query(sort: \Scrapbook.createdAt, order: .reverse) private var books: [Scrapbook]
    @Query(sort: \ScrapbookPage.order) private var pages: [ScrapbookPage]
    @Environment(\.modelContext) private var context
    @State private var creating = false
    @State private var opened: Opened?
    @State private var justCreated: Opened?
    @State private var deleting: Scrapbook?

    struct Opened: Hashable {
        var book: Scrapbook
        var startFilling: Bool
    }

    private var sorted: [Scrapbook] {
        books.filter(\.isFavorite) + books.filter { !$0.isFavorite }
    }

    var body: some View {
        ScrapScreen(hidesTabBar: false) {
            ScrapbooksContent(books: sorted, pages: pages, newBook: { creating = true },
                              open: { opened = Opened(book: $0, startFilling: false) },
                              favorite: { $0.isFavorite.toggle(); try? context.save() },
                              delete: { deleting = $0 })
        }
        .navigationDestination(item: $opened) { item in
            ScrapbookViewer(book: item.book, startFilling: item.startFilling)
        }
        .fullScreenCover(isPresented: $creating, onDismiss: {
            // Open the new book only once the cover has fully gone, so the push isn't lost.
            if let justCreated { opened = justCreated }
            justCreated = nil
        }) {
            NewScrapbookFlow(trip: nil) { book, manual in
                justCreated = Opened(book: book, startFilling: manual)
            }
        }
        .confirmationDialog("Delete this scrapbook?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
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

private struct ScrapbooksContent: View {
    let books: [Scrapbook]
    let pages: [ScrapbookPage]
    let newBook: () -> Void
    let open: (Scrapbook) -> Void
    let favorite: (Scrapbook) -> Void
    let delete: (Scrapbook) -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScrapTopBar(back: "Trips", label: "✦ The Field Journal")
                ScrapHeading(title: "Scrapbooks", subtitle: "A place for the pieces you kept.")
                Button(action: newBook) {
                    Text("+ New scrapbook").frame(maxWidth: .infinity)
                }
                .buttonStyle(JournalPrimaryButtonStyle())
                .accessibilityIdentifier("newScrapbook")
                HStack {
                    JournalLabel("Your books")
                    Spacer()
                    JournalLabel(String(format: "%02d volume%@", books.count, books.count == 1 ? "" : "s"), color: palette.secondary)
                }
                if books.isEmpty {
                    Text("No scrapbooks yet. Start one from a trip, some dates, or a blank book.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                        .padding(.vertical, 16)
                }
                ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                    let bookPages = pages.filter { $0.scrapbookID == book.id }
                    Group {
                        if index == 0 {
                            BigBookCard(book: book, pages: bookPages, favorite: { favorite(book) })
                        } else {
                            SmallBookCard(book: book, pages: bookPages)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { open(book) }
                    .contextMenu {
                        Button(book.isFavorite ? "Unstar" : "Star", systemImage: "star") { favorite(book) }
                        Button("Delete scrapbook", systemImage: "trash", role: .destructive) { delete(book) }
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Delete scrapbook") { delete(book) }
                }
                if !books.isEmpty {
                    Text("good days, kept close")
                        .font(ScrapFont.hand(24))
                        .foregroundStyle(palette.label)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}

/// "Dates · N pages", or "N pages" for a blank book.
private func bookDetail(_ book: Scrapbook, pageCount: Int) -> String {
    let pagesText = "\(pageCount) page\(pageCount == 1 ? "" : "s")"
    return [book.period.map { TripText.dates($0) }, pagesText].compactMap { $0 }.joined(separator: "  ·  ")
}

/// The book's cover photo: the first photo on its pages.
@MainActor
private func coverMemory(_ pages: [ScrapbookPage], store: MemoryStore) -> PhotoMemory? {
    let byKey = ScrapbookMemories.byKey(store)
    return pages.lazy.flatMap(\.keys).compactMap { byKey[$0] }.first
}

/// The big cover card (Figma Field kit "Card"): photo with tape and a star, title, dates · pages.
private struct BigBookCard: View {
    let book: Scrapbook
    let pages: [ScrapbookPage]
    let favorite: () -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let cover = coverMemory(pages, store: store) {
                    AssetThumbnail(memory: cover, width: 350, height: 190)
                } else {
                    KraftPaper()
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .clipped()
            .overlay(alignment: .top) { WashiTape().offset(y: 2) }
            .overlay(alignment: .bottomTrailing) {
                Button(action: favorite) {
                    Image(systemName: book.isFavorite ? "star.fill" : "star")
                        .font(.headline)
                        .foregroundStyle(Color(hex: 0xEFC986))
                        .frame(width: 44, height: 44)
                        .background(Color(hex: 0x1C2A38), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel(book.isFavorite ? "Unstar scrapbook" : "Star scrapbook")
            }
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(book.title.isEmpty ? "Untitled scrapbook" : book.title)
                        .font(JournalFont.cardTitle)
                        .foregroundStyle(palette.title)
                        .lineLimit(2)
                    Text(bookDetail(book, pageCount: pages.count)).foregroundStyle(palette.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.headline).foregroundStyle(palette.text)
            }
            .padding(18)
        }
        .background(palette.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// A smaller row: a tilted polaroid with tape, title, dates · pages.
private struct SmallBookCard: View {
    let book: Scrapbook
    let pages: [ScrapbookPage]
    @Environment(MemoryStore.self) private var store
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Color(hex: 0xFBF8F1)
                Group {
                    if let cover = coverMemory(pages, store: store) {
                        AssetThumbnail(memory: cover, width: 90, height: 76)
                    } else {
                        KraftPaper()
                    }
                }
                .frame(width: 90, height: 76)
                .clipped()
                .padding(.bottom, 14)
            }
            .frame(width: 102, height: 104)
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
            .overlay(alignment: .top) { GridTape(width: 40, height: 12).offset(y: -5) }
            .rotationEffect(.degrees(-4))
            VStack(alignment: .leading, spacing: 6) {
                Text(book.title.isEmpty ? "Untitled scrapbook" : book.title)
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.title)
                    .lineLimit(2)
                Text(bookDetail(book, pageCount: pages.count)).font(.subheadline).foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.headline).foregroundStyle(palette.text)
        }
        .padding(14)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Looks up memories by key. Only memories on the map count, so removed and missing ones drop out.
enum ScrapbookMemories {
    @MainActor
    static func byKey(_ store: MemoryStore) -> [String: PhotoMemory] {
        Dictionary(store.cities.flatMap(\.memories).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Photos and videos you can put on a page, oldest first.
    @MainActor
    static func media(_ store: MemoryStore) -> [PhotoMemory] {
        store.cities.flatMap(\.memories).filter { !$0.isNote }
            .sorted { ($0.takenAt ?? .distantPast) < ($1.takenAt ?? .distantPast) }
    }
}

/// The trip page's "Scrapbook" row: opens the trip's scrapbook, or starts one from the trip.
struct TripScrapbookView: View {
    let trip: Trip
    @Query(sort: \Scrapbook.createdAt) private var books: [Scrapbook]
    @State private var creating = false
    @State private var fillAfterCreate = false

    var body: some View {
        Group {
            if let book = books.first(where: { $0.tripID == trip.id.uuidString }) {
                ScrapbookViewer(book: book, back: "Trip", startFilling: fillAfterCreate)
            } else {
                ScrapScreen(hidesTabBar: false) {
                    EmptyTripScrapbook(trip: trip, start: { creating = true })
                }
            }
        }
        // Kept outside the if/else so the cover isn't torn down when the new book appears.
        .fullScreenCover(isPresented: $creating) {
            NewScrapbookFlow(trip: trip) { _, manual in fillAfterCreate = manual }
        }
    }
}

private struct EmptyTripScrapbook: View {
    let trip: Trip
    let start: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrapTopBar(back: "Trip", label: "Scrapbook")
            ScrapHeading(title: "Scrapbook", subtitle: "Turn \(TripText.dates(trip.span)) into a book of pages.")
            Text("Pick the photos and videos you want, choose a layout, and the pages fill themselves (or fill them yourself).")
                .foregroundStyle(palette.secondary)
            Button(action: start) {
                Text("Make this trip's scrapbook").frame(maxWidth: .infinity)
            }
            .buttonStyle(JournalPrimaryButtonStyle())
            .accessibilityIdentifier("startTripScrapbook")
            Spacer()
        }
        .padding(.horizontal, 20)
    }
}
