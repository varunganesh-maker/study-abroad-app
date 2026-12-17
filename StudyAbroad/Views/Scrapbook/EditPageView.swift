import SwiftData
import SwiftUI

/// Figma "11 · Edit page": drag photos onto each other to rearrange, tap a photo for Edit photo,
/// tap the title or note to write. Change layout, add photos (also from before/after the book's
/// dates), add a note, or delete the page.
struct EditPageView: View {
    let book: Scrapbook
    @Bindable var page: ScrapbookPage
    let jump: (Int) -> Void

    enum Route: Hashable { case layout, note, pageNote }

    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var editingSlot: Int?
    @State private var route: Route?
    @State private var adding: AddRequest?
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmingDelete = false
    @State private var addingSong = false
    @State private var addingSticker = false
    @State private var addingStub = false
    @State private var chosenExtra: PageExtra?
    @State private var noPlaceForMap = false

    struct AddRequest: Identifiable, Hashable {
        var extended: Bool
        /// The empty spot that was tapped: the first photo picked goes there.
        var slot: Int? = nil
        var id: Self { self }
    }

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let number = (pages.firstIndex { $0.id == page.id } ?? 0) + 1
        let byKey = ScrapbookMemories.byKey(store)
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: "Viewer", label: String(format: "Page %02d of %02d", number, pages.count))
                        ScrapHeading(title: "Edit page", subtitle: "Drag to rearrange. Tap a photo for more options.")
                        PageCanvas(page: page, number: number, total: pages.count, memories: byKey,
                                   caption: { store.caption(for: $0) }, mode: .edit,
                                   onTapSlot: { slot in
                                       if page.slots.indices.contains(slot), byKey[page.slots[slot].key] != nil {
                                           editingSlot = slot
                                       } else {
                                           adding = AddRequest(extended: false, slot: slot)
                                       }
                                   },
                                   onDropSlot: { from, to in
                                       let index = number - 1
                                       ScrapbookMaker.edit(pages, context: context) {
                                           ScrapbookEditor.swap(.init(page: index, slot: from), .init(page: index, slot: to), in: &$0)
                                       }
                                   },
                                   onTapNote: { route = .pageNote },
                                   onTapTitle: { newTitle = page.title; renaming = true },
                                   onTapExtra: { chosenExtra = $0 },
                                   onMoveExtra: { update($0) })
                        ScrapOptionRow(title: "Change layout",
                                       detail: "\(page.layout.name)  ·  Preset or custom",
                                       action: { route = .layout }) {
                            Image(systemName: "square.grid.3x3").foregroundStyle(JournalSettings.palette(themeRaw).text).frame(width: 28)
                        }
                        HStack(spacing: 10) {
                            Button { adding = AddRequest(extended: false) } label: { Text("+ Add photos").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                            Button { route = .note } label: { Text("+ Add note").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                        }
                        HStack(spacing: 10) {
                            Button { addMap(byKey: byKey) } label: { Text("+ Map").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                                .accessibilityIdentifier("addMapSnippet")
                            Button { addingSong = true } label: { Text("+ Song").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                                .accessibilityIdentifier("addSongButton")
                        }
                        .disabled(page.extras.count >= PageExtra.maxPerPage)
                        HStack(spacing: 10) {
                            Button { addingSticker = true } label: { Text("+ Sticker").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                                .accessibilityIdentifier("addStickerButton")
                            Button { addingStub = true } label: { Text("+ Ticket stub").frame(maxWidth: .infinity) }
                                .buttonStyle(JournalSecondaryButtonStyle())
                                .accessibilityIdentifier("addStubButton")
                        }
                        .disabled(page.extras.count >= PageExtra.maxPerPage)
                        if book.period != nil {
                            Button("+ Add from before/after these dates") { adding = AddRequest(extended: true) }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(JournalSettings.palette(themeRaw).label)
                        }
                        Button("Delete this page", role: .destructive) { confirmingDelete = true }
                            .font(.subheadline)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: "Done editing", arrow: false) { dismiss() }
            }
        }
        .navigationDestination(item: $editingSlot) { slot in
            EditPhotoView(book: book, page: page, slot: slot, close: { editingSlot = nil })
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .layout: ChangeLayoutView(book: book, page: page, number: number)
            case .note: AddNoteView(book: book, page: page, pageNumber: number, slot: nil, backTitle: "Edit page")
            case .pageNote: AddNoteView(book: book, page: page, pageNumber: number, slot: nil, backTitle: "Edit page",
                                        startOnPage: true)
            }
        }
        .sheet(item: $adding) { request in
            AddMediaSheet(book: book, exclude: Set(pages.flatMap(\.keys)), startExtended: request.extended) { keys in
                var rest = keys
                if let slot = request.slot, page.slots.indices.contains(slot), let first = keys.first {
                    var slots = page.slots
                    slots[slot] = PageSlot(key: first)
                    page.slots = slots
                    book.pickedKeys = book.pickedKeys + [first]
                    rest.removeFirst()
                    try? context.save()
                }
                let added = ScrapbookMaker.add(rest, to: page, in: book, pages: pages, context: context)
                if added > 0 { jump(number - 1) }
            }
        }
        .alert("Page title", isPresented: $renaming) {
            TextField("e.g. The long way round", text: $newTitle)
            Button("Save") {
                page.title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                try? context.save()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $addingSong) {
            AddSongView { song in add(song) }
        }
        .sheet(isPresented: $addingSticker) {
            StickerPickerView { sticker in
                // A little scatter, so several stickers don't land exactly on top of each other.
                let n = Double(page.extras.count % 5)
                add(PageExtra(kind: .sticker, x: 0.25 + n * 0.12, y: 0.42 + (n.truncatingRemainder(dividingBy: 2)) * 0.1,
                              tilt: n.truncatingRemainder(dividingBy: 2) == 0 ? -6 : 5, title: sticker.id))
            }
        }
        .sheet(isPresented: $addingStub) {
            AddStubView { stub in add(stub) }
        }
        .confirmationDialog(extraName(chosenExtra), isPresented: Binding(
            get: { chosenExtra != nil }, set: { if !$0 { chosenExtra = nil } }), titleVisibility: .visible,
                            presenting: chosenExtra) { extra in
            Button("Bigger") { var e = extra; e.scale += 0.15; update(e.clamped) }
            Button("Smaller") { var e = extra; e.scale -= 0.15; update(e.clamped) }
            Button("Tilt the other way") { var e = extra; e.tilt = -(e.tilt == 0 ? 3 : e.tilt); update(e.clamped) }
            Button("Remove from page", role: .destructive) {
                page.extras = page.extras.filter { $0.id != extra.id }
                try? context.save()
            }
        } message: { _ in
            Text("Drag it to move it around the page.")
        }
        .alert("No place to show yet", isPresented: $noPlaceForMap) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Add a photo with a place to this page (or this book) first, and the map shows where it was.")
        }
        .confirmationDialog("Delete this page?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete page", role: .destructive) {
                // Leave the screen first, so nothing redraws a page that's gone.
                let doomed = page
                jump(max(0, number - 2))
                dismiss()
                DispatchQueue.main.async { ScrapbookMaker.delete(doomed, from: pages, context: context) }
            }
        } message: {
            Text("The photos on it stay in Photos and in this book's tray.")
        }
    }

    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    // MARK: Maps and songs

    private func extraName(_ extra: PageExtra?) -> String {
        switch extra?.kind {
        case .song: "Song"
        case .sticker: "Sticker"
        case .stub: "Ticket stub"
        default: "Map"
        }
    }

    private func add(_ extra: PageExtra) {
        var extras = page.extras
        guard extras.count < PageExtra.maxPerPage else { return }
        var placed = extra
        // Don't drop it right on top of one already there: step down-right until the spot is free.
        var tries = 0
        while tries < 6, extras.contains(where: { abs($0.x - placed.x) < 0.12 && abs($0.y - placed.y) < 0.1 }) {
            placed.x = placed.x + 0.14 > 0.85 ? 0.2 : placed.x + 0.14
            placed.y = placed.y + 0.11 > 0.85 ? 0.3 : placed.y + 0.11
            tries += 1
        }
        extras.append(placed.clamped)
        page.extras = extras
        try? context.save()
    }

    private func update(_ extra: PageExtra) {
        page.extras = page.extras.map { $0.id == extra.id ? extra : $0 }
        try? context.save()
    }

    /// A map of where this page's photos were taken (or, on a page with none yet, the book's).
    private func addMap(byKey: [String: PhotoMemory]) {
        let own = page.keys.compactMap { byKey[$0] }
        let source = own.isEmpty ? book.pickedKeys.compactMap { byKey[$0] } : own
        guard let first = source.first else {
            noPlaceForMap = true
            return
        }
        let center = MapSnippetRenderer.region(for: source.map(\.coordinate))?.center ?? first.coordinate
        add(PageExtra(kind: .map, x: 0.78, y: 0.72, tilt: 4, latitude: center.latitude, longitude: center.longitude,
                      title: store.city(containing: first.id)?.name ?? ""))
    }
}

/// Figma "12 · Change page layout": pick another preset or your own, for this page only.
struct ChangeLayoutView: View {
    let book: Scrapbook
    let page: ScrapbookPage
    let number: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selected: PageLayout
    @State private var custom: [SlotFrame]
    @State private var makingOwn = false

    init(book: Scrapbook, page: ScrapbookPage, number: Int) {
        self.book = book
        self.page = page
        self.number = number
        _selected = State(initialValue: page.layout)
        _custom = State(initialValue: page.layout == .custom ? page.customFrames : PageLayout.customStart(count: 3))
    }

    private var hint: String {
        let photos = page.keys.count
        let fits = PageLayout.slotCount(selected, custom: custom)
        let keeps = page.note.isEmpty ? "Your existing photos stay on this page." : "Your existing photos and note stay on this page."
        if photos > fits {
            let extra = photos - fits
            return "\(extra) item\(extra == 1 ? "" : "s") won't fit and will wait in the book's tray, notes and all (Fill a page)."
        }
        return keeps.replacingOccurrences(of: "photos", with: "photos and videos")
    }

    var body: some View {
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrapTopBar(back: "Edit page", label: String(format: "Page %02d · Layout", number))
                        ScrapHeading(title: "Change page layout", subtitle: "Change this page without changing the rest.")
                        LayoutChoices(selected: selected, custom: custom, choose: { selected = $0 }, makeYourOwn: { makingOwn = true })
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                // Right above the button, so the tray warning is seen before applying.
                ScrapHint(text: hint).padding(.horizontal, 20).padding(.top, 8)
                ScrapBottomButton(title: "Apply to this page", arrow: false) {
                    ScrapbookMaker.setLayout(selected, customFrames: custom, on: page, in: book, context: context)
                    dismiss()
                }
            }
        }
        .navigationDestination(isPresented: $makingOwn) {
            ScrapScreen {
                CustomLayoutStep(frames: $custom, backTitle: "Layouts", buttonTitle: "Use on this page",
                                 back: { makingOwn = false }) {
                    selected = .custom
                    makingOwn = false
                }
            }
        }
    }
}

/// Figma "13 · Edit photo": Move, Swap, Replace from camera roll (and Remove, and a note).
struct EditPhotoView: View {
    let book: Scrapbook
    let page: ScrapbookPage
    let slot: Int
    /// Goes all the way back to Edit page.
    let close: () -> Void

    enum Route: Hashable { case move, swap, replace, note }

    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var route: Route?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let number = (pages.firstIndex { $0.id == page.id } ?? 0) + 1
        let slots = page.slots
        let memory = slots.indices.contains(slot) ? ScrapbookMemories.byKey(store)[slots[slot].key] : nil
        ScrapScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScrapTopBar(back: "Edit page", label: String(format: "Page %02d · Photo", number), onBack: close)
                    ScrapHeading(title: "Edit photo", subtitle: "Choose what to do with this photo.")
                    if let memory {
                        ScrapPolaroid(memory: memory, caption: slots[slot].note.isEmpty ? store.caption(for: memory.id).firstLine
                                                                                        : slots[slot].note.firstLine)
                            .frame(width: 290, height: 280)
                            .rotationEffect(.degrees(-4))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    row("Move", "Send this photo to a spot on another page.", "arrow.up.right") { route = .move }
                    row("Swap", "Trade places with a photo already in this book.", "arrow.left.arrow.right") { route = .swap }
                    row("Replace from camera roll", "Keep this spot and choose a different photo.", "photo.on.rectangle") { route = .replace }
                    row("Note on this photo", "Use a note you wrote, or write a new one.", "text.quote") { route = .note }
                    row("Remove from page", "Leaves an empty spot. The photo stays in Photos.", "minus.circle") {
                        ScrapbookMaker.edit(pages, context: context) {
                            ScrapbookEditor.remove(.init(page: number - 1, slot: slot), in: &$0)
                        }
                        close()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .move: MovePickPageView(book: book, page: page, slot: slot, close: close)
            case .swap: SwapPhotoView(book: book, page: page, slot: slot, close: close)
            case .replace: ReplacePhotoView(book: book, page: page, slot: slot, close: close)
            case .note: AddNoteView(book: book, page: page, pageNumber: number, slot: slot, backTitle: "Edit photo")
            }
        }
    }

    private func row(_ title: String, _ detail: String, _ icon: String, action: @escaping () -> Void) -> some View {
        ScrapOptionRow(title: title, detail: detail, action: action) {
            Image(systemName: icon).foregroundStyle(JournalSettings.palette(themeRaw).text).frame(width: 28)
        }
    }

    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
}

/// "Selected photo / Page 1 · The long way round" card used by Swap and Move.
private struct SelectedPhotoCard: View {
    let memory: PhotoMemory?
    let title: String
    let detail: String
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let memory { AssetThumbnail(memory: memory, width: 72, height: 64) } else { KraftPaper() }
            }
            .frame(width: 72, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(palette.text)
                Text(detail).font(.subheadline).foregroundStyle(palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private func pageName(_ page: ScrapbookPage, number: Int) -> String {
    page.title.isEmpty ? "Page \(number)" : page.title
}

/// Figma "14 · Swap photo": tap another photo in the book to trade places.
struct SwapPhotoView: View {
    let book: Scrapbook
    let page: ScrapbookPage
    let slot: Int
    let close: () -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var chosen: ScrapbookEditor.Spot?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        let from = ScrapbookEditor.Spot(page: pages.firstIndex { $0.id == page.id } ?? 0, slot: slot)
        let others: [SwapChoice] = pages.enumerated().flatMap { index, item in
            item.slots.enumerated().compactMap { slotIndex, entry -> SwapChoice? in
                let spot = ScrapbookEditor.Spot(page: index, slot: slotIndex)
                guard spot != from, let memory = byKey[entry.key] else { return nil }
                return SwapChoice(spot: spot, memory: memory)
            }
        }
        let current = page.slots.indices.contains(slot) ? byKey[page.slots[slot].key] : nil
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: "Edit photo", label: "Swap · Pick a photo")
                        ScrapHeading(title: "Swap photo", subtitle: "Tap another photo in this scrapbook to swap.")
                        SelectedPhotoCard(memory: current, title: "Selected photo",
                                          detail: "Page \(from.page + 1)  ·  \(pageName(page, number: from.page + 1))")
                        JournalLabel("Tap a photo to swap").padding(.top, 4)
                        if others.isEmpty {
                            Text("There's no other photo in this book yet.").foregroundStyle(JournalSettings.palette(themeRaw).secondary)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 22) {
                            ForEach(others) { choice in
                                let spot = choice.spot
                                let memory = choice.memory
                                ScrapPolaroid(memory: memory, caption: "Page \(spot.page + 1)", tape: false)
                                    .frame(height: 150)
                                    .rotationEffect(.degrees(spot.slot % 2 == 0 ? -3 : 2.5))
                                    .overlay(alignment: .topTrailing) {
                                        if chosen == spot {
                                            Image(systemName: "checkmark").font(.caption.weight(.bold))
                                                .foregroundStyle(Color(hex: 0x131A22))
                                                .frame(width: 26, height: 26)
                                                .background(Color(hex: 0xEFC986), in: Circle())
                                                .padding(8)
                                        }
                                    }
                                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(chosen == spot ? Color(hex: 0xA0703A) : .clear, lineWidth: 3))
                                    .onTapGesture { chosen = spot }
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("\(memory.kindName) on page \(spot.page + 1)")
                                    .accessibilityAddTraits(chosen == spot ? [.isButton, .isSelected] : .isButton)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: chosen.map { "Swap with photo on page \($0.page + 1)" } ?? "Pick a photo to swap",
                                  arrow: false, enabled: chosen != nil) {
                    guard let chosen else { return }
                    ScrapbookMaker.edit(pages, context: context) { ScrapbookEditor.swap(from, chosen, in: &$0) }
                    close()
                }
            }
        }
    }

    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    struct SwapChoice: Identifiable {
        var spot: ScrapbookEditor.Spot
        var memory: PhotoMemory
        var id: ScrapbookEditor.Spot { spot }
    }
}

/// Figma "15 · Replace photo": pick one item; it takes the same spot.
struct ReplacePhotoView: View {
    let book: Scrapbook
    let page: ScrapbookPage
    let slot: Int
    let close: () -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var picked: [String] = []
    @State private var widened: TripSpan?
    @State private var choosingDates = false

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let number = (pages.firstIndex { $0.id == page.id } ?? 0) + 1
        let shown = widened ?? book.period
        let current = page.slots.indices.contains(slot) ? page.slots[slot].key : ""
        let used = Set(pages.flatMap(\.keys))
        let all = ScrapbookMemories.media(store).filter { $0.id != current && !used.contains($0.id) }
        let items = shown.map { TripMemories.memories(in: $0, from: all) } ?? Array(all.reversed())
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: "Edit photo", label: "Replace · Camera roll")
                        ScrapHeading(title: "Replace photo", subtitle: "Pick one item. It'll stay in the same spot.")
                        ChipRow {
                            ScrapChip(title: shown.map { TripText.dates($0) } ?? "All dates")
                            if book.period != nil {
                                ScrapChip(title: "+ Add from before/after these dates") { choosingDates = true }
                            }
                        }
                        MediaGrid(items: items, picked: $picked, limit: 1)
                        ScrapHint(text: "Replacing the photo on page \(number).")
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: "Replace photo", arrow: false, enabled: !picked.isEmpty) {
                    guard let key = picked.first else { return }
                    book.pickedKeys = book.pickedKeys + [key]
                    ScrapbookMaker.edit(pages, context: context) {
                        ScrapbookEditor.replace(.init(page: number - 1, slot: slot), with: key, in: &$0)
                    }
                    close()
                }
            }
        }
        .navigationDestination(isPresented: $choosingDates) {
            ScrapScreen {
                MoreDatesStep(period: book.period, start: (widened ?? book.period)?.start ?? .now,
                              end: (widened ?? book.period)?.end ?? .now, selectedCount: picked.count,
                              back: { choosingDates = false }) { start, end in
                    widened = TripSpan(start: start, end: end)
                    choosingDates = false
                }
            }
        }
    }
}

/// Figma "16 · Move photo · Pick a page".
struct MovePickPageView: View {
    let book: Scrapbook
    let page: ScrapbookPage
    let slot: Int
    let close: () -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var target: Int?
    @State private var picking = false

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        let from = pages.firstIndex { $0.id == page.id } ?? 0
        let current = page.slots.indices.contains(slot) ? byKey[page.slots[slot].key] : nil
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ScrapTopBar(back: "Edit photo", label: "Move · Step 1 of 2")
                        ScrapHeading(title: "Pick a page", subtitle: "Choose the page you want to move this photo to.")
                        SelectedPhotoCard(memory: current, title: "Moving from page \(from + 1)", detail: pageName(page, number: from + 1))
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, item in
                            if index != from {
                                let open = item.slots.filter { byKey[$0.key] == nil }.count
                                ScrapOptionRow(title: pageName(item, number: index + 1),
                                               detail: open == 0 ? "Full" : "\(open) open spot\(open == 1 ? "" : "s")",
                                               accessory: open == 0 ? .none : .check(target == index),
                                               highlighted: target == index,
                                               action: { if open > 0 { target = index } }) {
                                    PageNumberThumb(memory: item.keys.compactMap { byKey[$0] }.first, number: index + 1)
                                }
                                .opacity(open == 0 ? 0.55 : 1)
                            }
                        }
                        // Never a dead end: a fresh page always has room.
                        // The page is only made on "Go to new page", so tapping around adds nothing.
                        ScrapOptionRow(title: "A new page", detail: "Added at the end of the book",
                                       accessory: .check(target == pages.count), highlighted: target == pages.count,
                                       action: { target = pages.count }) {
                            Image(systemName: "plus").font(.title3.weight(.semibold))
                                .foregroundStyle(ScrapColors.ink)
                                .frame(width: 70, height: 66)
                                .background(ScrapColors.kraft, in: RoundedRectangle(cornerRadius: 4))
                        }
                        .accessibilityIdentifier("moveToNewPage")
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: target.map { $0 == pages.count ? "Go to new page" : "Go to page \($0 + 1)" } ?? "Pick a page",
                                  enabled: target != nil) {
                    if target == pages.count {
                        _ = ScrapbookMaker.addPage(to: book, after: pages, context: context)
                    }
                    // Next tick, so the new page is in the list when the next screen looks it up.
                    DispatchQueue.main.async { picking = true }
                }
            }
        }
        .navigationDestination(isPresented: $picking) {
            if let target, pages.indices.contains(target) {
                MovePickSpotView(book: book, from: .init(page: from, slot: slot), target: pages[target], targetIndex: target, close: close)
            }
        }
    }
}

/// Little photo with the page number under it (Pick a page rows).
private struct PageNumberThumb: View {
    let memory: PhotoMemory?
    let number: Int

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if let memory { AssetThumbnail(memory: memory, width: 60, height: 48) } else { KraftPaper() }
            }
            .frame(width: 60, height: 48)
            .clipped()
            Text(String(format: "%02d", number)).font(.caption2.weight(.bold)).foregroundStyle(ScrapColors.ink)
        }
        .padding(5)
        .background(ScrapColors.kraft, in: RoundedRectangle(cornerRadius: 4))
    }
}

/// Figma "17 · Move photo · Pick a spot": tap an empty spot, then "Move photo here".
struct MovePickSpotView: View {
    let book: Scrapbook
    let from: ScrapbookEditor.Spot
    let target: ScrapbookPage
    let targetIndex: Int
    let close: () -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var chosen: Int?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        let moving = pages.indices.contains(from.page) && pages[from.page].slots.indices.contains(from.slot)
            ? byKey[pages[from.page].slots[from.slot].key] : nil
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: "Pages", label: "Move · Step 2 of 2")
                        ScrapHeading(title: "Pick a spot", subtitle: "Tap an empty spot to place the photo.")
                        SelectedPhotoCard(memory: moving, title: "Moving to page \(targetIndex + 1)",
                                          detail: pageName(target, number: targetIndex + 1))
                        PageCanvas(page: target, number: targetIndex + 1, total: pages.count, memories: byKey,
                                   caption: { store.caption(for: $0) }, mode: .pickSpot(chosen: chosen),
                                   onTapSlot: { slot in if byKey[target.slots[slot].key] == nil { chosen = slot } })
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: "Move photo here", arrow: false, enabled: chosen != nil) {
                    guard let chosen else { return }
                    ScrapbookMaker.edit(pages, context: context) {
                        let to = ScrapbookEditor.Spot(page: targetIndex, slot: chosen)
                        // A spot whose photo is gone from the app counts as empty.
                        if ScrapbookEditor.isValid(to, in: $0) { $0[to.page][to.slot] = PageSlot() }
                        ScrapbookEditor.move(from: from, to: to, in: &$0)
                    }
                    close()
                }
            }
        }
        .onAppear {
            let byKey = ScrapbookMemories.byKey(store)
            chosen = target.slots.firstIndex { byKey[$0.key] == nil }
        }
    }
}

/// Pick photos to add (from the book's dates, or before/after them).
struct AddMediaSheet: View {
    let book: Scrapbook
    let exclude: Set<String>
    var startExtended = false
    let add: ([String]) -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String] = []
    @State private var widened: TripSpan?
    @State private var choosingDates = false

    var body: some View {
        let shown = widened ?? book.period
        let all = ScrapbookMemories.media(store).filter { !exclude.contains($0.id) }
        let items = shown.map { TripMemories.memories(in: $0, from: all) } ?? Array(all.reversed())
        ScrapScreen {
            if choosingDates {
                MoreDatesStep(period: book.period, start: shown?.start ?? .now, end: shown?.end ?? .now,
                              selectedCount: picked.count, backTitle: "Add photos", label: "More dates",
                              back: { choosingDates = false }) { start, end in
                    widened = TripSpan(start: start, end: end)
                    choosingDates = false
                }
            } else {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ScrapTopBar(back: "Cancel", label: "Add photos")
                            ScrapHeading(title: "Add photos", subtitle: "Empty spots fill first; extra photos get new pages.")
                            ChipRow {
                                ScrapChip(title: shown.map { TripText.dates($0) } ?? "All dates")
                                if book.period != nil {
                                    ScrapChip(title: "+ Add from before/after these dates") { choosingDates = true }
                                }
                            }
                            if items.isEmpty {
                                ScrapHint(text: "Nothing new to add from these dates. Try + Add from before/after these dates.")
                            }
                            MediaGrid(items: items, picked: $picked)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                    }
                    ScrapBottomButton(title: picked.isEmpty ? "Pick photos to add" : "Add \(picked.count) item\(picked.count == 1 ? "" : "s")",
                                      arrow: false, enabled: !picked.isEmpty) {
                        add(picked)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { if startExtended { choosingDates = true } }
    }
}
