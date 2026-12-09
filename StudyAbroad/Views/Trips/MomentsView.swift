import SwiftData
import SwiftUI

/// A leg's look in Moments (Figma "Moments · Timeline / Theme picker"). Each leg has its own theme;
/// entries stay in one timeline.
enum LegTheme: String, CaseIterable {
    /// Rust ink, postmarks and grid tape.
    case tramTicket
    /// Sea-glass hues and field sketches.
    case tidalNotes

    var name: String {
        switch self {
        case .tramTicket: "Tram ticket"
        case .tidalNotes: "Tidal notes"
        }
    }

    var blurb: String {
        switch self {
        case .tramTicket: "rust ink, postmarks and grid tape"
        case .tidalNotes: "sea-glass hues and field sketches"
        }
    }

    /// Chapter header and picker card background (dark, so its text is light).
    var background: Color {
        switch self {
        case .tramTicket: Color(hex: 0x463536)
        case .tidalNotes: Color(hex: 0x283E42)
        }
    }

    /// The number tile ("01") colour (light, so its text is dark).
    var tile: Color {
        switch self {
        case .tramTicket: Color(hex: 0xE3A48D)
        case .tidalNotes: Color(hex: 0x9BC8BE)
        }
    }

    static let backgroundRGBs = [JournalPalette.rgb(0x463536), JournalPalette.rgb(0x283E42)]
    static let tileRGBs = [JournalPalette.rgb(0xE3A48D), JournalPalette.rgb(0x9BC8BE)]

    /// Leg's chosen theme, else cities get Tram ticket and road-trip stops Tidal notes.
    static func of(_ leg: TripLeg) -> LegTheme {
        LegTheme(rawValue: leg.themeRaw) ?? (leg.isStop ? .tidalNotes : .tramTicket)
    }
}

/// "Moments": one running timeline, a chapter per leg, each memory as a pinned polaroid.
struct MomentsView: View {
    let trip: Trip
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \TripLeg.order) private var allLegs: [TripLeg]
    @Query private var allHighlights: [TripHighlight]
    @Query(filter: #Predicate<Visit> { $0.rating != nil }) private var ratedVisits: [Visit]
    @State private var playing: ViewerRequest?
    @State private var choosingThemes = false

    private var legs: [TripLeg] { allLegs.filter { $0.tripID == trip.id } }

    private var memories: [PhotoMemory] {
        TripMemories.memories(in: trip.span, from: store.cities.flatMap(\.memories))
    }

    private var chapters: [TripMemories.Chapter] {
        let sorterLegs = legs.enumerated().map { TripSorter.Leg(index: $0.offset, span: $0.element.span, coordinate: $0.element.coordinate) }
        return TripMemories.chapters(memories, legs: sorterLegs)
    }

    private var starredKeys: Set<String> {
        Set(allHighlights.filter { $0.tripID == trip.id && $0.kind == .memory }.map(\.key))
    }

    var body: some View {
        JournalPage {
            MomentsContent(trip: trip, legs: legs, chapters: chapters, starred: starredKeys,
                           caption: { store.caption(for: $0) }, rating: rating(for:),
                           themes: { choosingThemes = true },
                           open: { memory in playing = ViewerRequest(memories: memories, start: memory, title: trip.name) },
                           star: toggleStar)
        }
        .fullScreenCover(item: $playing) { request in
            MemoryViewer(title: request.title, memories: request.memories, start: request.start)
        }
        .navigationDestination(isPresented: $choosingThemes) {
            LegThemePicker(legs: legs, covers: chapters.map { $0.memories.first { !$0.isNote } })
        }
    }

    /// The rating of a place you rated, if this memory was taken there that day.
    private func rating(for memory: PhotoMemory) -> Double? {
        guard let date = memory.takenAt else { return nil }
        return ratedVisits.first { visit in
            Calendar.current.isDate(visit.arrival, inSameDayAs: date)
                && PlaceDetails.meters(visit.coordinate, memory.coordinate) <= 150
        }?.rating
    }

    private func toggleStar(_ memory: PhotoMemory) {
        if let existing = allHighlights.first(where: { $0.tripID == trip.id && $0.kind == .memory && $0.key == memory.id }) {
            context.delete(existing)
        } else {
            context.insert(TripHighlight(tripID: trip.id, kind: .memory, key: memory.id))
        }
        try? context.save()
    }
}

private struct MomentsContent: View {
    let trip: Trip
    let legs: [TripLeg]
    let chapters: [TripMemories.Chapter]
    let starred: Set<String>
    let caption: (String) -> String
    let rating: (PhotoMemory) -> Double?
    let themes: () -> Void
    let open: (PhotoMemory) -> Void
    let star: (PhotoMemory) -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                JournalTopBar(back: "Trip", label: "Trip journal") {
                    if !legs.isEmpty {
                        Button("Themes", action: themes).buttonStyle(JournalSecondaryButtonStyle())
                    }
                }
                Text("Moments").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                Text("A running timeline, one chapter per leg.").foregroundStyle(palette.secondary)
                if chapters.isEmpty {
                    Text("Photos, videos and notes from \(TripText.dates(trip.span)) show up here on their own.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                        .padding(.vertical, 20)
                }
                ForEach(chapters) { chapter in
                    if chapter.legIndex >= 0, chapter.legIndex < legs.count {
                        let leg = legs[chapter.legIndex]
                        ChapterHeader(number: chapter.legIndex + 1, leg: leg)
                        if chapter.memories.isEmpty {
                            upNext(leg)
                        }
                    }
                    ForEach(chapter.memories) { memory in
                        MomentCard(memory: memory, caption: caption(memory.id), rating: rating(memory),
                                   isStarred: starred.contains(memory.id),
                                   open: { open(memory) }, star: { star(memory) })
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private func upNext(_ leg: TripLeg) -> some View {
        let ahead = Calendar.current.startOfDay(for: leg.startDate) > .now
        return VStack(alignment: .leading, spacing: 4) {
            JournalLabel(ahead ? "Up next · \(leg.startDate.formatted(.dateTime.month(.abbreviated).day()))" : "No entries")
            Text(ahead ? "\(leg.name) is still ahead." : "Nothing from \(leg.name) yet.")
                .foregroundStyle(palette.text)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.inner.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// "01 Melbourne · FEB 14–15 / TRAM TICKET".
private struct ChapterHeader: View {
    let number: Int
    let leg: TripLeg

    var body: some View {
        let theme = LegTheme.of(leg)
        HStack(spacing: 14) {
            Text(String(format: "%02d", number))
                .font(.system(size: 22, weight: .regular, design: .serif))
                .foregroundStyle(Color(hex: 0x131A22))
                .frame(width: 52, height: 52)
                .background(theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.name).font(.system(size: 26, weight: .semibold, design: .serif)).foregroundStyle(Color(hex: 0xF4EBDA))
                Text("\(TripText.dates(leg.span))  /  \(theme.name)".uppercased())
                    .font(JournalFont.label)
                    .kerning(1)
                    .foregroundStyle(Color(hex: 0xF4EBDA).opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.top, 6)
    }
}

/// One memory: a polaroid with a bit of tape, the date and kind, the caption, and a place rating.
private struct MomentCard: View {
    let memory: PhotoMemory
    let caption: String
    let rating: Double?
    let isStarred: Bool
    let open: () -> Void
    let star: () -> Void
    @Environment(\.journal) private var palette

    private var kindName: String {
        switch memory.kind {
        case .photo: "Photo"
        case .video: "Video"
        case .text: "Note"
        case .voice: "Voice note"
        }
    }

    private var lines: (title: String, body: String) {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let newline = trimmed.firstIndex(of: "\n") else { return (trimmed, "") }
        return (String(trimmed[..<newline]), String(trimmed[trimmed.index(after: newline)...]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Polaroid(memory: memory)
            VStack(alignment: .leading, spacing: 6) {
                JournalLabel(subtitle)
                if !lines.title.isEmpty {
                    Text(lines.title)
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.title)
                        .lineLimit(2)
                }
                if !lines.body.isEmpty {
                    Text(lines.body).font(.subheadline).foregroundStyle(palette.secondary).lineLimit(4)
                }
                if lines.title.isEmpty {
                    Text("Add a caption from the viewer.").font(.subheadline).foregroundStyle(palette.secondary)
                }
                if let rating {
                    Text("★ \(rating.formatted(.number.precision(.fractionLength(1)))) · Place rating")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.label)
                }
            }
            Spacer(minLength: 0)
            Button(action: star) {
                Image(systemName: isStarred ? "star.fill" : "star")
                    .foregroundStyle(palette.label)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isStarred ? "Remove from highlights" : "Add to highlights")
        }
        .padding(16)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    private var subtitle: String {
        var parts = [memory.takenAt?.formatted(.dateTime.month(.abbreviated).day()) ?? "", kindName]
        if memory.isVideo && memory.duration > 0 { parts.append("\(Int(memory.duration.rounded())) sec") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// White-framed photo with a strip of tape on top and a play button on videos.
private struct Polaroid: View {
    let memory: PhotoMemory

    var body: some View {
        VStack(spacing: 0) {
            AssetThumbnail(memory: memory, width: 106, height: 92)
                .clipped()
                .overlay {
                    if memory.isVideo {
                        Image(systemName: "play.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Color(hex: 0x1C2A38).opacity(0.85), in: Circle())
                    }
                }
            Color.white.frame(height: 22)
        }
        .padding([.top, .horizontal], 6)
        .background(Color.white)
        .overlay(alignment: .top) {
            Rectangle().fill(Color(hex: 0xC9C4BA).opacity(0.9)).frame(width: 18, height: 16).offset(y: -8)
        }
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        .accessibilityHidden(true)
    }
}

/// "Leg themes": pick Tram ticket or Tidal notes for each leg.
struct LegThemePicker: View {
    let legs: [TripLeg]
    /// A photo from each leg for the theme cards (nil = none yet).
    let covers: [PhotoMemory?]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.journal) private var palette

    var body: some View {
        JournalPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ZStack {
                        JournalLabel("Journal styles")
                        HStack {
                            Spacer()
                            Button("Done") { try? context.save(); dismiss() }.buttonStyle(JournalPrimaryButtonStyle())
                        }
                    }
                    Text("Leg themes").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                    Text("Choose a look for each leg. Your entries stay in one timeline.").foregroundStyle(palette.secondary)
                    ForEach(Array(legs.enumerated()), id: \.element.persistentModelID) { index, leg in
                        JournalLabel("Leg \(String(format: "%02d", index + 1)) · \(leg.name)").padding(.top, 8)
                        ForEach(LegTheme.allCases, id: \.self) { theme in
                            themeCard(theme, leg: leg, cover: index < covers.count ? covers[index] : nil)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    private func themeCard(_ theme: LegTheme, leg: TripLeg, cover: PhotoMemory?) -> some View {
        let isOn = LegTheme.of(leg) == theme
        return Button {
            leg.themeRaw = theme.rawValue
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    if let cover {
                        AssetThumbnail(memory: cover, width: 320, height: 120)
                    } else {
                        RouteMap(legs: [leg])
                    }
                }
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.name).font(.system(size: 24, weight: .semibold, design: .serif)).foregroundStyle(Color(hex: 0xF4EBDA))
                        Text([leg.country, theme.blurb].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Color(hex: 0xF4EBDA).opacity(0.85))
                    }
                    Spacer()
                    Image(systemName: isOn ? "checkmark" : "circle")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(isOn ? Color(hex: 0x131A22) : Color(hex: 0xF4EBDA))
                        .frame(width: 56, height: 56)
                        .background(isOn ? Color(hex: 0xEFC986) : Color(hex: 0x1C2A38),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding(12)
            .background(theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
