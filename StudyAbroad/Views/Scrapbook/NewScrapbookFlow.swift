import SwiftData
import SwiftUI

/// Making a scrapbook (Figma frames 02-06, plus a first "name it" step Varun OK'd):
/// Start (name + trip / dates / blank) → Pick media (→ More dates) → Base template (→ Make your own)
/// → Fill your pages (Autofill or I'll fill it myself).
struct NewScrapbookFlow: View {
    /// Started from a trip's page: the trip is already chosen, so it opens on Pick media.
    let trip: Trip?
    /// Called with the new book; `true` = the person chose to fill the pages themselves.
    let created: (Scrapbook, Bool) -> Void

    enum Step { case start, media, moreDates, template, custom, fill }
    enum Source: Hashable { case trip(UUID), dates, blank }

    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @Query(sort: \TripLeg.order) private var legs: [TripLeg]
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .start
    @State private var title = ""
    @State private var source: Source = .dates
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
    @State private var endDate = Date.now
    /// Extended range from "More dates" (the book's own dates stay the same).
    @State private var shownStart: Date?
    @State private var shownEnd: Date?
    @State private var picked: [String] = []
    @State private var layout: PageLayout = .oneBig
    @State private var customFrames: [SlotFrame] = PageLayout.customStart(count: 3)
    @State private var autofill = true
    @State private var isCreating = false
    /// This view sits outside JournalPage, so it reads the theme itself.
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
    private var palette: JournalPalette { JournalSettings.palette(themeRaw) }

    private var chosenTrip: Trip? {
        if let trip { return trip }
        if case .trip(let id) = source { return trips.first { $0.id == id } }
        return nil
    }

    /// The book's dates (nil = blank).
    private var period: TripSpan? {
        if let chosenTrip { return chosenTrip.span }
        return source == .dates ? TripSpan(start: startDate, end: max(startDate, endDate)) : nil
    }

    /// What Pick media shows: the book's dates, widened by More dates.
    private var shownPeriod: TripSpan? {
        guard let period else { return nil }
        return TripSpan(start: min(period.start, shownStart ?? period.start), end: max(period.end, shownEnd ?? period.end))
    }

    var body: some View {
        ScrapScreen {
            Group {
                switch step {
                case .start: startStep
                case .media: mediaStep
                case .moreDates: MoreDatesStep(period: period, start: shownPeriod?.start ?? startDate, end: shownPeriod?.end ?? endDate,
                                               selectedCount: picked.count, back: { step = .media }) { start, end in
                    shownStart = start
                    shownEnd = end
                    step = .media
                }
                case .template: templateStep
                case .custom: CustomLayoutStep(frames: $customFrames, back: { step = .template }) {
                    layout = .custom
                    step = .fill
                }
                case .fill: fillStep
                }
            }
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.2), value: step)
        // New dates or a new trip: keep only the picks that still fall in them (picks you can't
        // see in the grid would otherwise still go into the book), and drop the widened range.
        .onChange(of: period) { _, newPeriod in
            shownStart = nil
            shownEnd = nil
            guard let newPeriod else { return }
            let byKey = ScrapbookMemories.byKey(store)
            picked = picked.filter { key in byKey[key]?.takenAt.map { newPeriod.contains($0) } ?? false }
        }
        .onAppear {
            if let trip {
                title = trip.name
                source = .trip(trip.id)
                step = .media
            } else if let first = trips.first {
                source = .trip(first.id)
            }
        }
    }

    // MARK: Start (not in the Figma; same pieces)

    private var startStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrapTopBar(back: "Books", label: "New scrapbook", onBack: { dismiss() })
                    ScrapHeading(title: "New scrapbook", subtitle: "Name it, then choose where the pieces come from.")
                    JournalField(title: "Name", text: $title,
                                 placeholder: chosenTrip?.name ?? "e.g. First week in Sydney")
                    JournalLabel("Start from").padding(.top, 4)
                    if !trips.isEmpty {
                        ForEach(trips.prefix(6)) { item in
                            ScrapOptionRow(title: item.name.isEmpty ? "Untitled trip" : item.name,
                                           detail: TripText.dates(item.span),
                                           accessory: .radio(source == .trip(item.id)), highlighted: source == .trip(item.id),
                                           action: { source = .trip(item.id) }) {
                                Image(systemName: "airplane").foregroundStyle(palette.accent).frame(width: 28)
                            }
                        }
                    }
                    ScrapOptionRow(title: "Pick dates", detail: "Any stretch of days", accessory: .radio(source == .dates),
                                   highlighted: source == .dates, action: { source = .dates }) {
                        Image(systemName: "calendar").foregroundStyle(palette.accent).frame(width: 28)
                    }
                    if source == .dates {
                        DateRows(start: $startDate, end: $endDate)
                    }
                    ScrapOptionRow(title: "Blank", detail: "No dates. Pick from all your photos.", accessory: .radio(source == .blank),
                                   highlighted: source == .blank, action: { source = .blank }) {
                        Image(systemName: "book.closed").foregroundStyle(palette.accent).frame(width: 28)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: "Pick media") { step = .media }
        }
    }

    // MARK: 02 · Pick media

    /// The dates chip, plus "+ Add from before/after these dates" when the book has dates.
    @ViewBuilder
    private var dateChips: some View {
        ScrapChip(title: shownPeriod.map { TripText.dates($0) } ?? "All dates")
        if period != nil {
            ScrapChip(title: "+ Add from before/after these dates") { step = .moreDates }
        }
    }

    private var mediaStep: some View {
        let shown = shownPeriod
        let all = ScrapbookMemories.media(store)
        let items = shown.map { span in TripMemories.memories(in: span, from: all) } ?? Array(all.reversed())
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrapTopBar(back: trip == nil ? "Start" : "Trip", label: "01 / 03 · Media",
                                onBack: { if trip == nil { step = .start } else { dismiss() } })
                    ScrapHeading(title: "Pick media", subtitle: "Select as many photos and videos as you like.")
                    JournalLabel(chosenTrip != nil ? "Trip dates" : (period != nil ? "Dates" : "All your photos"))
                    // Side by side when they fit, else stacked (the long chip was getting cut off).
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { dateChips }
                        VStack(alignment: .leading, spacing: 8) { dateChips }
                    }
                    HStack {
                        JournalLabel("Camera roll")
                        Spacer()
                        if let month = items.first?.takenAt {
                            JournalLabel(month.formatted(.dateTime.month(.wide)), color: palette.secondary)
                        }
                    }
                    if items.isEmpty {
                        Text(period == nil ? "No photos or videos on your map yet."
                                           : "No photos or videos from these dates yet. Try adding days before or after.")
                            .foregroundStyle(palette.secondary)
                            .padding(.vertical, 20)
                    }
                    MediaGrid(items: items, picked: $picked)
                    Text("\(picked.count) selected  ·  Numbers show the order you added them.")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: picked.isEmpty ? "Continue with no items" : "Continue with \(picked.count) item\(picked.count == 1 ? "" : "s")") {
                step = .template
            }
        }
    }

    // MARK: 04 · Base template

    private var templateStep: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScrapTopBar(back: "Media", label: "02 / 03 · Layout", onBack: { step = .media })
                    ScrapHeading(title: "Base template", subtitle: "This is a start. Change any page's layout later.")
                    LayoutChoices(selected: layout, custom: customFrames, choose: { layout = $0 }, makeYourOwn: { step = .custom })
                    Text("start with a little structure")
                        .font(ScrapFont.hand(24))
                        .foregroundStyle(palette.label)
                        .padding(.top, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: "Use this template") { step = .fill }
        }
    }

    // MARK: 06 · Fill your pages

    private var fillStep: some View {
        let byKey = ScrapbookMemories.byKey(store)
        let preview = picked.prefix(2).compactMap { byKey[$0] }
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrapTopBar(back: "Template", label: "03 / 03 · Fill",
                                onBack: { step = layout == .custom ? .custom : .template })
                    ScrapHeading(title: "Fill your pages",
                                 subtitle: picked.isEmpty ? "Start with empty pages and add photos as you go."
                                                          : "Start with all \(picked.count) items, or place them one by one.")
                    FillPreview(memories: preview, count: picked.count)
                        .frame(maxWidth: .infinity)
                    ScrapOptionRow(title: "Autofill", detail: "Place items in the order you added them.",
                                   accessory: .radio(autofill), highlighted: autofill, action: { autofill = true }) {
                        Image(systemName: "sparkle").foregroundStyle(palette.accent).frame(width: 24)
                    }
                    ScrapOptionRow(title: "I'll fill it myself", detail: "Start with empty slots you can tap.",
                                   accessory: .radio(!autofill), highlighted: !autofill, action: { autofill = false }) {
                        Image(systemName: "plus").foregroundStyle(palette.accent).frame(width: 24)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: autofill ? "Autofill scrapbook" : "Start filling", action: create)
                .accessibilityIdentifier("createScrapbook")
        }
    }

    private func create() {
        guard !isCreating else { return } // a fast double tap would make two books
        isCreating = true
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let book = ScrapbookMaker.create(
            title: typed.isEmpty ? (chosenTrip?.name ?? "Untitled scrapbook") : typed,
            subtitle: chosenTrip.map(subtitle(for:)) ?? "",
            period: period, tripID: chosenTrip?.id, picked: picked, layout: layout,
            customFrames: customFrames, autofill: autofill, into: context)
        let manual = !autofill && !picked.isEmpty
        dismiss()
        created(book, manual)
    }

    /// "Melbourne & Torquay" from the trip's legs, else what was typed under Places.
    private func subtitle(for trip: Trip) -> String {
        let names = legs.filter { $0.tripID == trip.id && !$0.isStop }.map(\.name)
        if !names.isEmpty { return names.prefix(3).formatted(.list(type: .and)) }
        return trip.placesText
    }
}

// MARK: Pieces

/// A labelled text field on a journal card.
struct JournalField: View {
    let title: String
    @Binding var text: String
    var placeholder = ""
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            JournalLabel(title)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(palette.secondary))
                .foregroundStyle(palette.text)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("scrapbookTitleField")
        }
    }
}

/// "From" / "Through" rows with a date picker each (Figma "More dates").
private struct DateRows: View {
    @Binding var start: Date
    @Binding var end: Date

    var body: some View {
        VStack(spacing: 10) {
            DateRow(title: "From", date: $start, step: -1)
            DateRow(title: "Through", date: $end, step: 1, minimum: start)
        }
        // Moving "From" past "Through" pushes "Through" along, so the range is never backwards.
        .onChange(of: start) { _, newStart in
            if end < newStart { end = newStart }
        }
    }
}

/// One "‹ From  Feb 12" row: the chevron moves the day by one, the date opens a picker.
struct DateRow: View {
    let title: String
    @Binding var date: Date
    /// -1 for "From" (chevron goes earlier), +1 for "Through" (chevron goes later).
    let step: Int
    var minimum: Date?
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(spacing: 14) {
            Button {
                date = Calendar.current.date(byAdding: .day, value: step, to: date) ?? date
                if let minimum, date < minimum { date = minimum }
            } label: {
                Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                    .font(.headline)
                    .foregroundStyle(palette.text)
                    .frame(width: 32, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(step < 0 ? "One day earlier" : "One day later")
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(palette.text)
            Spacer()
            DatePicker(title, selection: $date, in: (minimum ?? .distantPast)..., displayedComponents: .date)
                .labelsHidden()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 64)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Camera roll grid with numbered picks (the number is the order you tapped them).
struct MediaGrid: View {
    let items: [PhotoMemory]
    @Binding var picked: [String]
    /// At most this many can be picked (nil = no limit).
    var limit: Int?
    @Environment(\.journal) private var palette

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(items) { memory in
                let order = picked.firstIndex(of: memory.id)
                Button {
                    if let order {
                        picked.remove(at: order)
                    } else if limit == nil || picked.count < limit! {
                        picked.append(memory.id)
                    } else if limit == 1 {
                        picked = [memory.id]
                    }
                } label: {
                    Color.clear
                        .aspectRatio(0.95, contentMode: .fit)
                        .overlay { AssetThumbnail(memory: memory, side: 130) }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(order != nil ? palette.accent : .clear, lineWidth: 2.5)
                        }
                        .overlay(alignment: .topTrailing) {
                            if let order {
                                Group {
                                    if limit == 1 {
                                        Image(systemName: "checkmark").font(.caption.weight(.bold))
                                    } else {
                                        Text("\(order + 1)").font(.subheadline.weight(.bold))
                                    }
                                }
                                .foregroundStyle(palette.onAccent)
                                .frame(width: 26, height: 26)
                                .background(palette.accent, in: Circle())
                                .padding(6)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(memory.kindName), \(memory.takenAt?.formatted(date: .abbreviated, time: .shortened) ?? "")")
                .accessibilityAddTraits(order != nil ? .isSelected : [])
            }
        }
    }
}

/// Figma "03 · More dates": widen what Pick media shows without losing your picks.
struct MoreDatesStep: View {
    let period: TripSpan?
    @State var start: Date
    @State var end: Date
    let selectedCount: Int
    var backTitle = "Media"
    var label = "01 / 03 · Media"
    let back: () -> Void
    let show: (Date, Date) -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.journal) private var palette

    init(period: TripSpan?, start: Date, end: Date, selectedCount: Int, backTitle: String = "Media",
         label: String = "01 / 03 · Media", back: @escaping () -> Void, show: @escaping (Date, Date) -> Void) {
        self.period = period
        self.backTitle = backTitle
        self.label = label
        _start = State(initialValue: start)
        _end = State(initialValue: end)
        self.selectedCount = selectedCount
        self.back = back
        self.show = show
    }

    private var outside: [PhotoMemory] {
        let widened = TripMemories.memories(in: TripSpan(start: start, end: max(start, end)), from: ScrapbookMemories.media(store))
        guard let period else { return widened }
        return widened.filter { memory in !period.contains(memory.takenAt ?? .distantPast) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrapTopBar(back: backTitle, label: label, onBack: back)
                    ScrapHeading(title: "More dates", subtitle: "Look beyond your dates without losing your picks.")
                    DateRow(title: "From", date: $start, step: -1)
                    DateRow(title: "Through", date: $end, step: 1, minimum: start)
                    if let period {
                        JournalLabel("Outside \(TripText.dates(period))").padding(.top, 6)
                    }
                    if outside.isEmpty {
                        Text("Nothing extra in these days yet.").foregroundStyle(palette.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(outside.prefix(12)) { memory in
                                    VStack(alignment: .leading, spacing: 8) {
                                        AssetThumbnail(memory: memory, width: 180, height: 140)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .overlay(alignment: .top) { GridTape(width: 70, height: 16).offset(y: -6) }
                                        Text(outsideLabel(memory)).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                                    }
                                }
                            }
                            .padding(.top, 8)
                        }
                    }
                    if selectedCount > 0 {
                        ScrapHint(text: "Your \(selectedCount) selected item\(selectedCount == 1 ? "" : "s") stay selected.")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: "Show \(TripText.dates(TripSpan(start: start, end: max(start, end))))") {
                show(start, max(start, end))
            }
        }
    }

    private func outsideLabel(_ memory: PhotoMemory) -> String {
        guard let date = memory.takenAt else { return "" }
        let day = date.formatted(.dateTime.month(.abbreviated).day())
        guard let period else { return day }
        return "\(day)  ·  \(date < period.start ? "Before" : "After")"
    }
}

/// The five presets and "Make your own" (Base template and Change page layout).
struct LayoutChoices: View {
    let selected: PageLayout
    let custom: [SlotFrame]
    let choose: (PageLayout) -> Void
    let makeYourOwn: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(spacing: 10) {
            ForEach(PageLayout.presets, id: \.self) { layout in
                ScrapOptionRow(title: layout.name, detail: layout.detail, accessory: .radio(selected == layout),
                               highlighted: selected == layout, action: { choose(layout) }) {
                    LayoutThumbnail(frames: PageLayout.frames(layout))
                }
            }
            ScrapOptionRow(title: selected == .custom ? "Your own layout" : "Make your own",
                           detail: selected == .custom ? "\(custom.count) photo\(custom.count == 1 ? "" : "s") · tap to change"
                                                       : "Set the count and drag the slots.",
                           highlighted: selected == .custom, action: makeYourOwn) {
                if selected == .custom {
                    LayoutThumbnail(frames: custom)
                } else {
                    Image(systemName: "plus").font(.title3).foregroundStyle(palette.accent).frame(width: 52)
                }
            }
        }
    }
}

/// Figma "05 · Make your own": pick 1-6 photos per page, then drag each slot on the paper.
struct CustomLayoutStep: View {
    @Binding var frames: [SlotFrame]
    var backTitle = "Templates"
    var buttonTitle = "Use custom layout"
    let back: () -> Void
    let use: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScrapTopBar(back: backTitle, label: "02 / 03 · Custom", onBack: back)
                    ScrapHeading(title: "Make your own", subtitle: "Choose a photo count, then drag each slot.")
                    JournalLabel("Photos per page")
                    HStack(spacing: 8) {
                        ForEach(1...PageLayout.maxCustomSlots, id: \.self) { count in
                            let isOn = frames.count == count
                            Button("\(count)") { frames = PageLayout.customStart(count: count) }
                                .font(.headline)
                                .foregroundStyle(isOn ? palette.onAccent : palette.text)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(isOn ? palette.accent : palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                    SlotBoard(frames: $frames)
                    Text("Drag a slot to place it anywhere on the paper.").foregroundStyle(palette.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            ScrapBottomButton(title: buttonTitle, action: use)
        }
    }
}

/// Kraft board with dashed slots you can drag around ("DRAG TO ARRANGE").
private struct SlotBoard: View {
    @Binding var frames: [SlotFrame]
    @State private var dragStart: [Int: SlotFrame] = [:]

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 16
            let area = CGSize(width: proxy.size.width - inset * 2, height: proxy.size.height - inset * 2 - 24)
            ZStack(alignment: .topLeading) {
                KraftPaper()
                Text("DRAG TO ARRANGE")
                    .font(ScrapFont.label).kerning(1.2)
                    .foregroundStyle(ScrapColors.inkSoft)
                    .padding(inset)
                ForEach(Array(frames.enumerated()), id: \.offset) { index, frame in
                    EmptySlot(text: "Slot \(index + 1)")
                        .frame(width: frame.width * area.width, height: frame.height * area.height)
                        .offset(x: inset + frame.x * area.width, y: inset + 24 + frame.y * area.height)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    guard index < frames.count else { return }
                                    let base = dragStart[index] ?? frames[index]
                                    dragStart[index] = base
                                    var moved = base
                                    moved.x = base.x + value.translation.width / area.width
                                    moved.y = base.y + value.translation.height / area.height
                                    frames[index] = moved.clamped
                                }
                                .onEnded { _ in dragStart[index] = nil }
                        )
                        .accessibilityLabel("Slot \(index + 1)")
                }
            }
        }
        .aspectRatio(PageCanvas.size.width / PageCanvas.size.height * 1.05, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Two picked photos as taped polaroids on kraft paper, with "six little keepsakes" underneath.
private struct FillPreview: View {
    let memories: [PhotoMemory]
    let count: Int

    var body: some View {
        ZStack {
            KraftPaper()
            ForEach(Array(memories.enumerated()), id: \.element.id) { index, memory in
                ScrapPolaroid(memory: memory, caption: "", tape: true)
                    .frame(width: 150, height: 170)
                    .rotationEffect(.degrees(index == 0 ? -8 : 7))
                    .offset(x: index == 0 ? -50 : 55, y: index == 0 ? -30 : -10)
            }
            Text(FillPreview.words(count))
                .font(ScrapFont.hand(28))
                .foregroundStyle(ScrapColors.ink)
                .offset(y: 110)
        }
        .frame(width: 330, height: 290)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    /// "six little keepsakes".
    static func words(_ count: Int) -> String {
        let names = ["", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        switch count {
        case 0: return "a blank book to fill"
        case 1: return "one little keepsake"
        case 2..<names.count: return "\(names[count]) little keepsakes"
        default: return "\(count) little keepsakes"
        }
    }
}
