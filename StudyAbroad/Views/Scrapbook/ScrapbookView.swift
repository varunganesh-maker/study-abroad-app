import SwiftData
import SwiftUI

/// One scrapbook: swipe through its pages like a notebook. "Edit page" changes the page's template,
/// words and memories; "Pages" reorders, adds and deletes pages.
struct ScrapbookView: View {
    let scrapbook: Scrapbook
    var back = "Scrapbooks"
    @Environment(MemoryStore.self) private var store
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var current: UUID?
    @State private var editing: ScrapbookPage?
    @State private var arranging = false
    @State private var playing: ViewerRequest?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == scrapbook.id } }

    var body: some View {
        let byKey = ScrapbookMemories.byKey(store)
        JournalPage {
            VStack(alignment: .leading, spacing: 12) {
                JournalTopBar(back: back, label: "Scrapbook") {
                    Button("Pages") { arranging = true }
                        .buttonStyle(JournalSecondaryButtonStyle())
                        .accessibilityIdentifier("arrangePages")
                }
                .padding(.horizontal, 20)
                if pages.isEmpty {
                    Spacer()
                } else {
                    TabView(selection: $current) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                            let memories = page.memoryKeys.compactMap { byKey[$0] }
                            ScrapbookPageView(page: page, number: index, scrapbook: scrapbook, memories: memories,
                                              caption: { store.caption(for: $0) },
                                              open: { memory in
                                                  playing = ViewerRequest(memories: memories, start: memory, title: scrapbook.title)
                                              },
                                              edit: { editing = page })
                                .padding(.horizontal, 20)
                                .padding(.bottom, 40)
                                .tag(Optional(page.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .indexViewStyle(.page(backgroundDisplayMode: .always))
                }
                Button("Edit page") { editing = pages.first { $0.id == current } ?? pages.first }
                    .buttonStyle(JournalPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .disabled(pages.isEmpty)
                    .accessibilityIdentifier("editPage")
            }
        }
        .onAppear { if current == nil { current = pages.first?.id } }
        // The page you were on was deleted: go back to the first one.
        .onChange(of: pages.map(\.id)) { _, ids in
            if let current, ids.contains(current) { return }
            current = ids.first
        }
        .sheet(item: $editing) { page in
            ScrapbookPageEditor(page: page, scrapbook: scrapbook)
        }
        .sheet(isPresented: $arranging) {
            ArrangePagesView(scrapbook: scrapbook, jump: { current = $0 })
        }
        .fullScreenCover(item: $playing) { request in
            MemoryViewer(title: request.title, memories: request.memories, start: request.start)
        }
    }
}

/// Looks up memories by key. Only memories on the map count, so removed and missing ones drop out.
enum ScrapbookMemories {
    @MainActor
    static func byKey(_ store: MemoryStore) -> [String: PhotoMemory] {
        Dictionary(store.cities.flatMap(\.memories).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    @MainActor
    static func captioned(_ store: MemoryStore) -> Set<String> {
        Set(store.captions.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys)
    }
}

/// "Pages": drag to reorder, swipe to delete, add a page from a template. Tap a page to jump to it.
struct ArrangePagesView: View {
    let scrapbook: Scrapbook
    let jump: (UUID) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ScrapbookPage.order) private var allPages: [ScrapbookPage]
    @State private var adding: ScrapbookPage?

    private var pages: [ScrapbookPage] { allPages.filter { $0.scrapbookID == scrapbook.id } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        Button {
                            jump(page.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                Text(String(format: "%02d", index)).font(.system(.body, design: .serif)).foregroundStyle(.secondary)
                                Image(systemName: page.template.icon).frame(width: 24)
                                VStack(alignment: .leading) {
                                    Text(page.template == .cover ? "Cover" : (page.title.isEmpty ? page.template.name : page.title))
                                    Text("\(page.template.name) · \(page.memoryKeys.count) memor\(page.memoryKeys.count == 1 ? "y" : "ies")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                    .onMove(perform: move)
                    .onDelete(perform: delete)
                } footer: {
                    Text("Drag ≡ to reorder. Deleting a page never deletes the photos or notes on it.")
                }
                Section("Add a page") {
                    ForEach(ScrapbookTemplate.allCases, id: \.self) { template in
                        Button {
                            add(template)
                        } label: {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(template.name)
                                    Text(template.blurb).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: template.icon)
                            }
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .sheet(item: $adding) { page in
                ScrapbookPageEditor(page: page, scrapbook: scrapbook)
            }
        }
        .lightSheet()
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = pages
        ordered.move(fromOffsets: source, toOffset: destination)
        ScrapbookMaker.renumber(ordered)
        try? context.save()
    }

    private func delete(at offsets: IndexSet) {
        var ordered = pages
        for offset in offsets { context.delete(ordered[offset]) }
        ordered.remove(atOffsets: offsets)
        ScrapbookMaker.renumber(ordered)
        try? context.save()
    }

    private func add(_ template: ScrapbookTemplate) {
        let page = ScrapbookPage(scrapbookID: scrapbook.id, order: (pages.last?.order ?? -1) + 1, template: template)
        context.insert(page)
        try? context.save()
        jump(page.id)
        adding = page
    }
}
