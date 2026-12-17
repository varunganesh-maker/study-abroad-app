import PhotosUI
import SwiftData
import SwiftUI

/// The trip's daybook (Figma "Itinerary · Logged / Planned / Empty / Add plan / Feb 14 / Feb 17").
/// A notebook page per day showing all 24 hours (Varun, Dec 8). Future days hold plans; today and
/// earlier days are a log, where each event can hold the photos you took.
struct ItineraryView: View {
    let trip: Trip
    @Environment(\.modelContext) private var context
    @Query(sort: \ItineraryItem.start) private var allItems: [ItineraryItem]
    @Query private var allHighlights: [TripHighlight]
    @Query private var allNotes: [TripDayNote]
    @State private var day: Date
    @State private var editingNote = false
    @State private var noteDraft = ""
    @State private var adding = false
    @State private var draftTime = ""
    @State private var draftPlan = ""
    @State private var editing: ItineraryItem?
    @State private var pickingWantToGo = false

    init(trip: Trip) {
        self.trip = trip
        let days = trip.span.days()
        let today = Calendar.current.startOfDay(for: .now)
        _day = State(initialValue: days.contains(today) ? today : (days.first ?? today))
    }

    private var items: [ItineraryItem] {
        let calendar = Calendar.current
        return allItems.filter { $0.tripID == trip.id && calendar.isDate($0.start, inSameDayAs: day) }
    }

    private var dayKey: String { ItineraryView.dayKey(day) }

    private var dayNote: TripDayNote? {
        allNotes.first { $0.tripID == trip.id && $0.dayKey == dayKey }
    }

    private var isDayStarred: Bool {
        allHighlights.contains { $0.tripID == trip.id && $0.kind == .day && $0.key == dayKey }
    }

    var body: some View {
        JournalPage {
            ItineraryContent(
                trip: trip, day: $day, items: items, adding: adding,
                draftTime: $draftTime, draftPlan: $draftPlan, isDayStarred: isDayStarred,
                add: { startAdding(at: nil) }, done: placeDraft, cancelAdd: { adding = false },
                tapTime: { startAdding(at: $0) }, open: { editing = $0 },
                note: dayNote?.text ?? "", editNote: { noteDraft = dayNote?.text ?? ""; editingNote = true },
                starDay: toggleDayStar, wantToGo: { pickingWantToGo = true })
        }
        // The tab bar's glass showed the beige paper through it (white labels on tan, ~2:1 in the
        // dark theme). The notebook is a detail screen, so it goes full height instead.
        .toolbar(.hidden, for: .tabBar)
        .alert("A line about today", isPresented: $editingNote) {
            TextField("The city woke up slowly today.", text: $noteDraft)
            Button("Save", action: saveNote)
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $editing) { item in
            ItineraryItemEditor(item: item, trip: trip)
        }
        .navigationDestination(isPresented: $pickingWantToGo) {
            WantToGoPickerView { place in
                pickingWantToGo = false
                draftPlan = place.name
                adding = true
            }
        }
    }

    static func dayKey(_ day: Date) -> String {
        day.formatted(.iso8601.year().month().day())
    }

    private func startAdding(at time: Date?) {
        if let time {
            draftTime = "\(time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))) – "
                + time.addingTimeInterval(3600).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        }
        adding = true
    }

    private func placeDraft() {
        let plan = draftPlan.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !plan.isEmpty, let range = PlanTimeParser.parseRange(draftTime, on: day) else { return }
        let item = ItineraryItem(tripID: trip.id, start: range.start, end: range.end, title: plan)
        item.placeName = currentLegName(at: range.start)
        context.insert(item)
        try? context.save()
        draftPlan = ""
        draftTime = ""
        adding = false
    }

    private func currentLegName(at date: Date) -> String {
        let legs = (try? context.fetch(FetchDescriptor<TripLeg>())) ?? []
        let mine = legs.filter { $0.tripID == trip.id }.sorted { $0.order < $1.order }
        let sorterLegs = mine.enumerated().map { TripSorter.Leg(index: $0.offset, span: $0.element.span, coordinate: $0.element.coordinate) }
        guard let index = TripSorter.legIndex(date: date, coordinate: nil, legs: sorterLegs) else { return "" }
        return mine[index].name
    }

    private func saveNote() {
        let text = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = dayNote {
            if text.isEmpty { context.delete(existing) } else { existing.text = text }
        } else if !text.isEmpty {
            context.insert(TripDayNote(tripID: trip.id, dayKey: dayKey, text: text))
        }
        try? context.save()
    }

    private func toggleDayStar() {
        if let existing = allHighlights.first(where: { $0.tripID == trip.id && $0.kind == .day && $0.key == dayKey }) {
            context.delete(existing)
        } else {
            context.insert(TripHighlight(tripID: trip.id, kind: .day, key: dayKey))
        }
        try? context.save()
    }
}

// MARK: Page

private struct ItineraryContent: View {
    let trip: Trip
    @Binding var day: Date
    let items: [ItineraryItem]
    let adding: Bool
    @Binding var draftTime: String
    @Binding var draftPlan: String
    let isDayStarred: Bool
    let add: () -> Void
    let done: () -> Void
    let cancelAdd: () -> Void
    let tapTime: (Date) -> Void
    let open: (ItineraryItem) -> Void
    let note: String
    let editNote: () -> Void
    let starDay: () -> Void
    let wantToGo: () -> Void
    @Environment(\.journal) private var palette

    private var days: [Date] { trip.span.days() }
    private var mode: ItineraryMode { ItineraryMode.of(day: day) }
    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    private var draftIsValid: Bool {
        !draftPlan.trimmingCharacters(in: .whitespaces).isEmpty && PlanTimeParser.parseRange(draftTime, on: day) != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JournalTopBar(back: "Trip", label: "Daybook") {
                    if adding {
                        Button("Done", action: done)
                            .buttonStyle(JournalPrimaryButtonStyle())
                            .disabled(!draftIsValid)
                            .opacity(draftIsValid ? 1 : 0.5)
                    } else {
                        Button("+ Add", action: add).buttonStyle(JournalPrimaryButtonStyle())
                    }
                }
                Text(adding ? "Add a plan" : "Itinerary").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                DayChips(days: days, selection: $day)
                HStack {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).month(.wide).day()))
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.title)
                    Spacer()
                    if mode == .log && !adding {
                        Button(action: starDay) {
                            Label(isDayStarred ? "Starred" : "Star day", systemImage: isDayStarred ? "star.fill" : "star")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(JournalSecondaryButtonStyle())
                    } else {
                        JournalLabel(stateLabel)
                    }
                }
                Notebook(day: day, items: items, mode: mode, height: adding ? 270 : 520, tapTime: tapTime, open: open)
                    .overlay(alignment: .bottomTrailing) {
                        if mode == .log && !adding {
                            DayNoteLine(text: note, edit: editNote)
                        }
                    }
                if adding {
                    AddPlanCard(time: $draftTime, plan: $draftPlan, cancel: cancelAdd)
                }
                HStack {
                    Button(action: wantToGo) {
                        Text("+ Add from Want to go").foregroundStyle(palette.label)
                    }
                    .buttonStyle(JournalSecondaryButtonStyle())
                    Spacer()
                    JournalLabel(footerLabel)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var stateLabel: String {
        switch mode {
        case .plan: items.isEmpty ? "Future · Empty" : "Future · Plan"
        case .log: isToday ? "Today · Log" : "Past · Log"
        }
    }

    private var footerLabel: String {
        if adding { return day.formatted(.dateTime.month(.abbreviated).day()) }
        if isToday { return "Today · Log" }
        let index = (days.firstIndex(of: Calendar.current.startOfDay(for: day)) ?? 0) + 1
        return "Day \(index) / \(days.count)"
    }
}

/// Feb 14 · Feb 15 · … chips; the chosen day is gold.
private struct DayChips: View {
    let days: [Date]
    @Binding var selection: Date
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(days, id: \.self) { day in
                        let isOn = Calendar.current.isDate(day, inSameDayAs: selection)
                        Button {
                            selection = day
                        } label: {
                            Text(day.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.headline)
                                .foregroundStyle(isOn ? palette.onAccent : palette.text)
                                .padding(.horizontal, 14)
                                .frame(minWidth: 74, minHeight: 52)
                                .background(isOn ? palette.accent : .clear,
                                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .id(day)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .padding(4)
            }
            .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { proxy.scrollTo(Calendar.current.startOfDay(for: selection), anchor: .center) }
        }
    }
}

/// "TIME & PLAN": type a time ("14:00 – 16:00", "2-4pm") and what you're doing; Done places the block.
private struct AddPlanCard: View {
    @Binding var time: String
    @Binding var plan: String
    let cancel: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                JournalLabel("Time & plan")
                Spacer()
                Button("Cancel", action: cancel).font(.subheadline).foregroundStyle(palette.secondary)
            }
            row("Time") {
                TextField("", text: $time, prompt: Text("14:00 – 16:00").foregroundStyle(palette.secondary))
                    .keyboardType(.numbersAndPunctuation)
                    .accessibilityIdentifier("planTime")
            }
            row("Plan") {
                TextField("", text: $plan, prompt: Text("Torquay lookout").foregroundStyle(palette.secondary))
                    .accessibilityIdentifier("planTitle")
            }
            Text("Tap Done to place this block on the grid.").font(.footnote).foregroundStyle(palette.secondary)
        }
        .padding(16)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
        HStack {
            Text(label).foregroundStyle(palette.secondary)
            field()
                .multilineTextAlignment(.trailing)
                .font(.headline)
                .foregroundStyle(palette.text)
                .tint(palette.accent)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .background(palette.inner, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: The notebook page

/// Paper colours of the notebook (the same in both themes: the paper is always light, so its text is
/// always dark, per the contrast rule).
enum NotebookPaper {
    static let paper = Color(hex: 0xEEE3CC)
    static let spine = Color(hex: 0xD2BB8F)
    static let line = Color(hex: 0xC9A77F)
    static let ink = Color(hex: 0x2B2620)
    static let faintInk = Color(hex: 0x5C4C3A)
    static let blocks = [Color(hex: 0xC8D6C3), Color(hex: 0xE6C397)]
    static let paperRGB = JournalPalette.rgb(0xEEE3CC)
    static let inkRGB = JournalPalette.rgb(0x2B2620)
    static let faintInkRGB = JournalPalette.rgb(0x5C4C3A)
    static let blockRGBs = [JournalPalette.rgb(0xC8D6C3), JournalPalette.rgb(0xE6C397)]
}

/// The spiral notebook with all 24 hours (00:00 to 23:00), scrolled to the morning or the first
/// event. Tap an empty hour to add a plan there; tap a block to open it.
private struct Notebook: View {
    let day: Date
    let items: [ItineraryItem]
    let mode: ItineraryMode
    let height: CGFloat
    let tapTime: (Date) -> Void
    let open: (ItineraryItem) -> Void

    private let grid = DayGrid(hourHeight: 98)
    private let timeColumn: CGFloat = 92

    private var blocks: [DayGrid.Block] {
        grid.layout(items.map { ($0.start, $0.end) }, on: day)
    }

    /// Hour to scroll to: the first event, else 8 AM.
    private var anchorHour: Int {
        let first = items.map { Calendar.current.component(.hour, from: $0.start) }.min() ?? 8
        return max(0, min(first, 8))
    }

    var body: some View {
        HStack(spacing: 0) {
            Spiral()
                .frame(width: 34)
                .background(NotebookPaper.spine)
            ZStack {
                NotebookPaper.paper
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        page
                    }
                    .onAppear { proxy.scrollTo(anchorHour, anchor: .top) }
                    .onChange(of: day) { _, _ in proxy.scrollTo(anchorHour, anchor: .top) }
                }
                if items.isEmpty && mode == .plan {
                    BlankPageCard()
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var page: some View {
        ZStack(alignment: .topLeading) {
            // Hour lines and labels.
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                    HourRow(hour: hour, timeColumn: timeColumn)
                        .frame(height: grid.hourHeight)
                        .id(hour)
                }
            }
            // Vertical margin line.
            Rectangle().fill(NotebookPaper.line).frame(width: 1, height: grid.totalHeight).offset(x: timeColumn - 34)
            // Tap anywhere empty to add a plan at that time.
            Color.clear
                .contentShape(Rectangle())
                .frame(height: grid.totalHeight)
                .padding(.leading, timeColumn - 34)
                .onTapGesture { location in
                    tapTime(grid.time(atY: location.y, on: day))
                }
            GeometryReader { geometry in
                let width = geometry.size.width - (timeColumn - 34) - 24
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let block = blocks[index]
                    let columnWidth = width / CGFloat(block.columns)
                    EventBlock(item: item, mode: mode, color: NotebookPaper.blocks[index % 2], height: block.height - 4)
                        .frame(width: columnWidth - 6, height: block.height - 4)
                        .offset(x: timeColumn - 34 + 12 + CGFloat(block.column) * columnWidth, y: block.y + 2)
                        .onTapGesture { open(item) }
                }
            }
            .frame(height: grid.totalHeight)
        }
        .frame(height: grid.totalHeight)
    }
}

private struct HourRow: View {
    let hour: Int
    let timeColumn: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Text(String(format: "%02d:00", hour))
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NotebookPaper.faintInk)
                    .frame(width: timeColumn - 34, alignment: .center)
                    .padding(.top, 6)
                Spacer()
            }
            Spacer(minLength: 0)
            Rectangle().fill(NotebookPaper.line).frame(height: 1).padding(.leading, timeColumn - 34)
        }
    }
}

/// The spiral rings down the notebook's left edge.
private struct Spiral: View {
    var body: some View {
        GeometryReader { geometry in
            let count = max(Int(geometry.size.height / 33), 1)
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { _ in
                    HStack(spacing: 0) {
                        Capsule().fill(Color(hex: 0x2B2F36)).frame(width: 20, height: 4)
                        Circle().fill(Color(hex: 0x5C4C3A)).frame(width: 10, height: 10)
                    }
                    .frame(height: 33)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityHidden(true)
    }
}

/// One plan or logged event on the grid.
private struct EventBlock: View {
    let item: ItineraryItem
    let mode: ItineraryMode
    let color: Color
    let height: CGFloat

    private var timeLine: String {
        let format = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        let times = "\(item.start.formatted(format))–\(item.end.formatted(format))"
        return item.placeName.isEmpty ? times : "\(times) · \(item.placeName)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline).foregroundStyle(NotebookPaper.ink).lineLimit(height > 70 ? 2 : 1)
                if height > 44 {
                    Text(timeLine).font(.caption.weight(.semibold)).foregroundStyle(NotebookPaper.faintInk).lineLimit(1)
                }
                if mode == .log && height > 80 {
                    Label("\(item.photoKeys.count) photo\(item.photoKeys.count == 1 ? "" : "s") · Log", systemImage: "star.fill")
                        .font(.caption)
                        .foregroundStyle(NotebookPaper.faintInk)
                }
            }
            Spacer(minLength: 0)
            if mode == .log, let first = item.photoKeys.first, height > 60 {
                CoverPhoto(assetID: first, height: min(height - 20, 76))
                    .frame(width: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The handwritten line at the bottom of a logged day ("The city woke up slowly today."). Tap to write it.
private struct DayNoteLine: View {
    let text: String
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            Text(text.isEmpty ? "+ a line about today" : text)
                .font(.system(size: 20, weight: .regular, design: .serif).italic())
                .foregroundStyle(text.isEmpty ? NotebookPaper.faintInk : NotebookPaper.ink)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(NotebookPaper.paper.opacity(0.92), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .padding(.leading, 70)
        .accessibilityLabel(text.isEmpty ? "Write a line about today" : "Day note: \(text)")
    }
}

/// "A blank page. Add a plan whenever you're ready." on an empty future day.
private struct BlankPageCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A blank page.").font(.system(size: 30, weight: .semibold, design: .serif)).foregroundStyle(NotebookPaper.ink)
            Text("Add a plan whenever you’re ready.").font(.subheadline).foregroundStyle(NotebookPaper.ink)
        }
        .padding(18)
        .background(Color(hex: 0xF6EEDD), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(alignment: .top) { WashiTape().scaleEffect(0.8).offset(x: -30, y: -12) }
        .allowsHitTesting(false)
    }
}
