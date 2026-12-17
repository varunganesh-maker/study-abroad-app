import SwiftData
import SwiftUI
import UIKit

/// Figma "08-10 · Viewer": the book with a real page-curl flip, 1 page or a 2-page spread,
/// "All pages", and Edit page / + Add note. Tap a photo to open it, an empty spot to fill it,
/// the title to rename the page, the star to keep it.
struct ScrapbookViewer: View {
    let book: Scrapbook
    var back = "Books"
    var startFilling = false

    enum Route: Hashable {
        case editPage(UUID)
        case fill(UUID, slot: Int?)
        case addNote(UUID, slot: Int?, onPage: Bool = false)
        case overview
    }

    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @AppStorage("scrapbookSpread") private var spread = false
    @State private var index = 0
    @State private var route: Route?
    @State private var playing: ViewerRequest?
    @State private var playingSong: PageExtra?
    @State private var renaming: ScrapbookPage?
    @State private var newTitle = ""
    @State private var didStartFilling = false
    /// In the 2-page view, "Edit page" / "+ Add note" first ask which of the two pages.
    @State private var choosingSide: SideAction?

    enum SideAction: Identifiable {
        case edit, note
        var id: Self { self }
    }

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        ScrapScreen(hidesTabBar: false) {
            ViewerContent(book: book, back: back, pages: pages, memories: byKey, spread: $spread, index: $index,
                          caption: { store.caption(for: $0) },
                          tapSlot: { page, slot in tap(page: page, slot: slot, byKey: byKey) },
                          tapNote: { route = .addNote($0.id, slot: nil, onPage: true) },
                          tapTitle: { newTitle = $0.title; renaming = $0 },
                          star: { $0.isStarred.toggle(); try? context.save() },
                          tapExtra: { if $0.kind == .song { playingSong = $0 } },
                          edit: { act(.edit, pages: pages) },
                          addNote: { act(.note, pages: pages) },
                          overview: { route = .overview })
        }
        .navigationDestination(item: $route) { route in
            destination(route)
        }
        .fullScreenCover(item: $playing) { request in
            MemoryViewer(title: request.title, memories: request.memories, start: request.start)
        }
        .sheet(item: $playingSong) { song in
            SongPlayerSheet(extra: song)
        }
        .alert("Page title", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("e.g. The long way round", text: $newTitle)
            Button("Save") {
                renaming?.title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                try? context.save()
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog(choosingSide == .note ? "Add a note to which page?" : "Edit which page?",
                            isPresented: Binding(get: { choosingSide != nil }, set: { if !$0 { choosingSide = nil } }),
                            titleVisibility: .visible, presenting: choosingSide) { action in
            ForEach(visible(pages), id: \.self) { number in
                let page = pages[number]
                Button(page.title.isEmpty ? "Page \(number + 1)" : "Page \(number + 1) · \(page.title)") {
                    open(action, page)
                }
            }
        }
        .onAppear(perform: fillAfterCreating)
        // From a trip page the viewer appears before "I'll fill it myself" is known.
        .onChange(of: startFilling) { _, _ in fillAfterCreating() }
        .onChange(of: pages.count) { _, count in
            setIndex(min(index, max(0, count - 1)))
        }
        .onChange(of: spread) { _, _ in setIndex(index) }
    }

    private func fillAfterCreating() {
        if startFilling, !didStartFilling, let first = pages.first {
            didStartFilling = true
            route = .fill(first.id, slot: nil)
        }
    }

    /// In the 2-page view the index is always the left page of a spread.
    private func setIndex(_ value: Int) {
        let clamped = max(0, value)
        index = spread ? clamped - clamped % 2 : clamped
    }

    /// The page(s) on screen: one, or the two of a spread.
    private func visible(_ pages: [ScrapbookPage]) -> [Int] {
        (spread ? [index, index + 1] : [index]).filter { pages.indices.contains($0) }
    }

    private func act(_ action: SideAction, pages: [ScrapbookPage]) {
        let shown = visible(pages)
        if shown.count > 1 {
            choosingSide = action
        } else if let page = shown.first.map({ pages[$0] }) ?? pages.first {
            open(action, page)
        }
    }

    private func open(_ action: SideAction, _ page: ScrapbookPage) {
        switch action {
        case .edit: route = .editPage(page.id)
        case .note: route = .addNote(page.id, slot: nil)
        }
    }

    private func tap(page: ScrapbookPage, slot: Int, byKey: [String: PhotoMemory]) {
        let slots = page.slots
        guard slots.indices.contains(slot), let memory = byKey[slots[slot].key] else {
            route = .fill(page.id, slot: slot)
            return
        }
        let all = pages.flatMap(\.keys).compactMap { byKey[$0] }
        playing = ViewerRequest(memories: all, start: memory, title: book.title)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .editPage(let id):
            if let page = pages.first(where: { $0.id == id }) {
                EditPageView(book: book, page: page, jump: { setIndex($0) })
            }
        case .fill(let id, let slot):
            if let page = pages.first(where: { $0.id == id }) {
                FillPageView(book: book, startPage: page, startSlot: slot, creating: startFilling && slot == nil,
                             jump: { setIndex($0) })
            }
        case .addNote(let id, let slot, let onPage):
            if let page = pages.first(where: { $0.id == id }) {
                AddNoteView(book: book, page: page, pageNumber: (pages.firstIndex(where: { $0.id == id }) ?? 0) + 1,
                            slot: slot, backTitle: "Viewer", startOnPage: onPage)
            }
        case .overview:
            PageOverviewView(book: book, currentID: pages.indices.contains(index) ? pages[index].id : nil,
                             jump: { setIndex($0) })
        }
    }
}

private struct ViewerContent: View {
    let book: Scrapbook
    let back: String
    let pages: [ScrapbookPage]
    let memories: [String: PhotoMemory]
    @Binding var spread: Bool
    @Binding var index: Int
    let caption: (String) -> String
    let tapSlot: (ScrapbookPage, Int) -> Void
    let tapNote: (ScrapbookPage) -> Void
    let tapTitle: (ScrapbookPage) -> Void
    let star: (ScrapbookPage) -> Void
    let tapExtra: (PageExtra) -> Void
    let edit: () -> Void
    let addNote: () -> Void
    let overview: () -> Void
    @Environment(\.journal) private var palette
    @Environment(MemoryStore.self) private var store

    /// What turns: single pages, or spreads of two.
    private var leafCount: Int { spread ? (pages.count + 1) / 2 : pages.count }
    private var leaf: Int { spread ? index / 2 : index }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrapTopBar(back: back, label: "✦ The Field Journal")
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title.isEmpty ? "Untitled scrapbook" : book.title)
                    .font(.system(size: 38, weight: .regular, design: .serif))
                    .foregroundStyle(palette.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text([book.subtitle, book.period.map { TripText.dates($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .foregroundStyle(palette.secondary)
            }
            HStack(spacing: 8) {
                segment("1 page", on: !spread) { spread = false }
                segment("2 pages", on: spread) { spread = true; index -= index % 2 }
                Spacer()
                Button(action: overview) {
                    Label("All pages", systemImage: "square.grid.3x3.fill").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(JournalSecondaryButtonStyle())
                .accessibilityIdentifier("allPages")
            }
            PageCurlView(count: leafCount, index: Binding(get: { leaf }, set: { index = spread ? $0 * 2 : $0 })) { leaf in
                AnyView(leafView(leaf).environment(store).environment(\.journal, palette))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(PageCurlKey(spread: spread, pages: pages.map(\.id)))
            HStack {
                arrow("chevron.left", enabled: leaf > 0) { index = max(0, spread ? index - 2 : index - 1) }
                Spacer()
                JournalLabel(pageLabel)
                Spacer()
                arrow("chevron.right", enabled: leaf < leafCount - 1) {
                    index = min(pages.count - 1, spread ? index + 2 : index + 1)
                }
            }
            HStack(spacing: 10) {
                Button(action: edit) { Text("Edit page").frame(maxWidth: .infinity) }
                    .buttonStyle(JournalPrimaryButtonStyle())
                    .accessibilityIdentifier("editPage")
                Button(action: addNote) { Text("+ Add note").frame(maxWidth: .infinity) }
                    .buttonStyle(JournalSecondaryButtonStyle())
                    .accessibilityIdentifier("addNote")
            }
            .disabled(pages.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private var pageLabel: String {
        guard !pages.isEmpty else { return "No pages" }
        if spread {
            let last = min(pages.count, index + 2)
            return last > index + 1 ? "Pages \(index + 1)–\(last) of \(pages.count)" : "Page \(index + 1) of \(pages.count)"
        }
        return "Page \(index + 1) of \(pages.count)"
    }

    @ViewBuilder
    private func leafView(_ leaf: Int) -> some View {
        if spread {
            HStack(spacing: 0) {
                ForEach([leaf * 2, leaf * 2 + 1], id: \.self) { number in
                    if pages.indices.contains(number) {
                        canvas(number)
                    } else {
                        Color.clear.aspectRatio(PageCanvas.size.width / PageCanvas.size.height, contentMode: .fit)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        } else if pages.indices.contains(leaf) {
            canvas(leaf).frame(maxHeight: .infinity)
        }
    }

    private func canvas(_ number: Int) -> some View {
        let page = pages[number]
        return PageCanvas(page: page, number: number + 1, total: pages.count,
                          label: number == 0 ? coverLabel : "", memories: memories, caption: caption,
                          onTapSlot: { tapSlot(page, $0) }, onTapNote: { tapNote(page) },
                          onTapTitle: { tapTitle(page) }, onStar: { star(page) }, onTapExtra: tapExtra)
    }

    /// First page: "VICTORIA / FEB 14–18"-style line from the book.
    private var coverLabel: String {
        [book.subtitle, book.period.map { TripText.dates($0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " / ")
    }

    private func segment(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? palette.onAccent : palette.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(on ? palette.accent : palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func arrow(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                .frame(width: 48, height: 44)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(icon == "chevron.left" ? "Previous page" : "Next page")
    }
}

/// Rebuilds the page-curl view when the mode or the set/order of pages changes.
private struct PageCurlKey: Hashable {
    var spread: Bool
    var pages: [UUID]
}

/// Pages that turn with Apple's page-curl animation (UIPageViewController). Swipe to turn; the
/// ‹ › buttons turn with the same curl.
struct PageCurlView: UIViewControllerRepresentable {
    let count: Int
    @Binding var index: Int
    let content: (Int) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        controller.view.backgroundColor = .clear
        // Taps belong to the page (photos, notes); turning is by swipe or the arrows.
        for recognizer in controller.gestureRecognizers where recognizer is UITapGestureRecognizer {
            recognizer.isEnabled = false
        }
        if count > 0 {
            controller.setViewControllers([context.coordinator.page(min(index, count - 1))], direction: .forward, animated: false)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(controller)
    }

    final class Page: UIHostingController<AnyView> {
        var index = 0
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PageCurlView
        var isTurning = false

        init(_ parent: PageCurlView) { self.parent = parent }

        /// Shows the page the binding asks for. A request that comes in mid-turn (fast taps on ‹ ›)
        /// is applied when the turn ends, so the label and the page never drift apart.
        func sync(_ controller: UIPageViewController) {
            guard parent.count > 0 else {
                controller.setViewControllers([blank()], direction: .forward, animated: false)
                return
            }
            guard !isTurning else { return }
            let target = min(max(0, parent.index), parent.count - 1)
            let shown = (controller.viewControllers?.first as? Page)?.index
            if let shown, shown == target {
                // Same page: just redraw it (a caption, note or photo may have changed).
                (controller.viewControllers?.first as? Page)?.rootView = parent.content(target)
                return
            }
            let direction: UIPageViewController.NavigationDirection = (shown ?? 0) <= target ? .forward : .reverse
            let animated = shown != nil
            isTurning = animated
            controller.setViewControllers([page(target)], direction: direction, animated: animated) { [weak self, weak controller] _ in
                guard let self else { return }
                self.isTurning = false
                if animated, let controller {
                    DispatchQueue.main.async { self.sync(controller) }
                }
            }
        }

        func page(_ index: Int) -> Page {
            let page = Page(rootView: parent.content(index))
            page.index = index
            page.view.backgroundColor = .clear
            return page
        }

        func blank() -> UIViewController {
            let controller = UIViewController()
            controller.view.backgroundColor = .clear
            return controller
        }

        func pageViewController(_ controller: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let index = (viewController as? Page)?.index, index > 0 else { return nil }
            return page(index - 1)
        }

        func pageViewController(_ controller: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let index = (viewController as? Page)?.index, index + 1 < parent.count else { return nil }
            return page(index + 1)
        }

        func pageViewController(_ controller: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            isTurning = true
        }

        func pageViewController(_ controller: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            if completed, let index = (controller.viewControllers?.first as? Page)?.index {
                parent.index = index
            }
            isTurning = false
            DispatchQueue.main.async { self.sync(controller) }
        }
    }
}

/// Figma "07 · Fill a page": tap an empty slot, then a photo from the tray of picked items.
struct FillPageView: View {
    let book: Scrapbook
    let startPage: ScrapbookPage
    let startSlot: Int?
    /// Right after "I'll fill it myself": the last step of making the book.
    var creating = false
    let jump: (Int) -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var pageIndex: Int?
    @State private var chosenSlot: Int?
    @State private var addingMore = false

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        let index = min(pageIndex ?? (pages.firstIndex { $0.id == startPage.id } ?? 0), max(0, pages.count - 1))
        let tray = ScrapbookEditor.unplaced(picked: book.pickedKeys, pages: pages.map(\.slots)).compactMap { byKey[$0] }
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: creating ? "Book" : "Viewer", label: creating ? "03 / 03 · Manual" : "Fill a page")
                        ScrapHeading(title: "Fill a page", subtitle: "Tap an empty slot to choose a photo or video.")
                        if pages.indices.contains(index) {
                            let page = pages[index]
                            PageCanvas(page: page, number: index + 1, total: pages.count, memories: byKey,
                                       caption: { store.caption(for: $0) },
                                       mode: .fill(chosen: chosenSlot ?? firstEmpty(page)),
                                       onTapSlot: { slot in if byKey[page.slots[slot].key] == nil { chosenSlot = slot } })
                            HStack {
                                stepButton("chevron.left", enabled: index > 0) { pageIndex = index - 1; chosenSlot = nil }
                                Spacer()
                                JournalLabel("Page \(index + 1) of \(pages.count)")
                                Spacer()
                                stepButton("chevron.right", enabled: index < pages.count - 1) { pageIndex = index + 1; chosenSlot = nil }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }
                // The tray stays in view above the button (it was hidden until you scrolled).
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        JournalLabel("Selected media  ·  \(tray.count) ready")
                        Spacer()
                        Button("+ More") { addingMore = true }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(JournalSettings.palette(themeRaw).label)
                    }
                    if tray.isEmpty {
                        ScrapHint(text: "Everything you picked is on a page. Tap + More to add photos or videos.")
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(tray) { memory in
                                    Button { place(memory, pages: pages, index: index) } label: {
                                        AssetThumbnail(memory: memory, width: 92, height: 80)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Place \(memory.kindName)")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                ScrapBottomButton(title: "Open scrapbook") {
                    jump(index)
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $addingMore) {
            AddMediaSheet(book: book, exclude: Set(book.pickedKeys + pages.flatMap(\.keys))) { keys in
                book.pickedKeys = book.pickedKeys + keys
                try? context.save()
            }
        }
        .onAppear { if chosenSlot == nil { chosenSlot = startSlot } }
    }

    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    /// A spot with nothing drawn in it (empty, or its photo is gone from the app).
    private func firstEmpty(_ page: ScrapbookPage) -> Int? {
        let byKey = ScrapbookMemories.byKey(store)
        return page.slots.firstIndex { byKey[$0.key] == nil }
    }

    private func place(_ memory: PhotoMemory, pages: [ScrapbookPage], index: Int) {
        guard pages.indices.contains(index) else { return }
        let page = pages[index]
        let byKey = ScrapbookMemories.byKey(store)
        guard let slot = chosenSlot.flatMap({ page.slots.indices.contains($0) && byKey[page.slots[$0].key] == nil ? $0 : nil })
                ?? firstEmpty(page) else {
            // This page is full: go to the next page with room.
            if let next = pages.indices.first(where: { $0 > index && self.firstEmpty(pages[$0]) != nil }) {
                pageIndex = next
                chosenSlot = nil
            }
            return
        }
        var slots = page.slots
        var notes = book.trayNotes
        slots[slot] = PageSlot(key: memory.id, note: notes.removeValue(forKey: memory.id) ?? "")
        page.slots = slots
        book.trayNotes = notes
        try? context.save()
        chosenSlot = firstEmpty(page)
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.semibold))
                .frame(width: 48, height: 44)
        }
        .buttonStyle(JournalSecondaryButtonStyle(fill: .card))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Figma "20 · Page overview": tap a page to jump to it, drag to reorder. Also add and delete pages.
struct PageOverviewView: View {
    let book: Scrapbook
    /// The page on screen in the viewer (by id, so the highlight follows it through a reorder).
    let currentID: UUID?
    let jump: (Int) -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var deleting: ScrapbookPage?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == book.id } }

    var body: some View {
        let pages = self.pages
        let byKey = ScrapbookMemories.byKey(store)
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: "Viewer", label: book.title)
                        ScrapHeading(title: "Page overview", subtitle: "Tap to jump. Hold the handle to reorder.")
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(Array(pages.enumerated()), id: \.element.id) { number, page in
                                OverviewCard(page: page, number: number + 1, total: pages.count, memories: byKey,
                                             isCurrent: page.id == currentID)
                                    .onTapGesture {
                                        jump(number)
                                        dismiss()
                                    }
                                    .draggable(page.id.uuidString)
                                    .dropDestination(for: String.self) { items, _ in
                                        guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
                                        move(id, to: number, pages: pages)
                                        return true
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        Button { deleting = page } label: {
                                            Image(systemName: "trash").font(.caption)
                                                .foregroundStyle(JournalSettings.palette(themeRaw).secondary) // on the card
                                                .frame(width: 36, height: 36)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Delete page \(number + 1)")
                                    }
                            }
                            AddPageCard {
                                _ = ScrapbookMaker.addPage(to: book, after: pages, context: context)
                            }
                        }
                        Text("Deleting a page keeps its photos in the book's tray.")
                            .font(.footnote)
                            .foregroundStyle(JournalSettings.palette(themeRaw).secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                ScrapBottomButton(title: "Done", arrow: false) { dismiss() }
            }
        }
        .confirmationDialog("Delete this page?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete page", role: .destructive) {
                // Delete on the next tick, after the viewer behind has let go of the page.
                if let doomed = deleting {
                    let all = pages
                    // Keep the viewer on the same page (or the one before a deleted current page).
                    if let number = all.firstIndex(where: { $0.id == doomed.id }),
                       let current = all.firstIndex(where: { $0.id == currentID }), number <= current {
                        jump(max(0, current - 1))
                    }
                    DispatchQueue.main.async { ScrapbookMaker.delete(doomed, from: all, context: context) }
                }
                deleting = nil
            }
        } message: {
            Text("The photos on it stay in Photos and in this book's tray.")
        }
    }

    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    private func move(_ id: UUID, to target: Int, pages: [ScrapbookPage]) {
        guard let from = pages.firstIndex(where: { $0.id == id }), from != target else { return }
        var ordered = pages
        let page = ordered.remove(at: from)
        ordered.insert(page, at: min(target, ordered.count))
        ScrapbookMaker.renumber(ordered)
        try? context.save()
    }
}

private struct OverviewCard: View {
    let page: ScrapbookPage
    let number: Int
    let total: Int
    let memories: [String: PhotoMemory]
    let isCurrent: Bool
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 4) {
                    // The page itself, small: its layout, photos and note.
                    PageCanvas(page: page, number: number, total: total, memories: memories,
                               caption: { _ in "" }, mode: .thumbnail)
                        .frame(height: 110)
                        .allowsHitTesting(false) // a tap anywhere on the card jumps to the page
                        .frame(maxWidth: .infinity)
                    Text(String(format: "%02d", number)).font(.caption.weight(.bold)).foregroundStyle(ScrapColors.ink)
                }
                .padding(6)
                .background(Color(hex: 0xFBF8F1))
                Image(systemName: "circle.grid.2x2.fill").font(.caption2).foregroundStyle(palette.secondary)
                    .padding(.top, 30)
                    .accessibilityHidden(true)
            }
            Text(page.title.isEmpty ? "Page \(number)" : page.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.text)
                .lineLimit(1)
        }
        .padding(10)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isCurrent ? palette.accent : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private struct AddPageCard: View {
    let action: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.title2)
                Text("Add page").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, minHeight: 130)
            .background(palette.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.secondary, style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addPage")
    }
}
