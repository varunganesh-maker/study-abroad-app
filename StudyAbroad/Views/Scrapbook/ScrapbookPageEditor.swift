import SwiftData
import SwiftUI

/// "Edit page": pick a template, write the page's heading and your own words, and choose which
/// memories are on it (drag to reorder, caption any of them). Changes save as you go.
struct ScrapbookPageEditor: View {
    @Bindable var page: ScrapbookPage
    let scrapbook: Scrapbook
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var captioning: PhotoMemory?

    var body: some View {
        let byKey = ScrapbookMemories.byKey(store)
        let keys = page.memoryKeys.filter { byKey[$0] != nil }
        // Keys not on the map right now (still loading, removed, or not on this phone) are kept.
        let missing = page.memoryKeys.filter { byKey[$0] == nil }
        NavigationStack {
            List {
                Section("Template") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(ScrapbookTemplate.allCases, id: \.self) { template in
                                templateChip(template)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Text(page.template.blurb).font(.footnote).foregroundStyle(.secondary)
                }
                if page.template != .cover {
                    Section("Heading") {
                        TextField("e.g. Sat, Feb 15", text: $page.title)
                            .accessibilityIdentifier("pageTitleField")
                    }
                }
                Section("Your words") {
                    TextField("Anything about this page… as long as you like", text: $page.text, axis: .vertical)
                        .lineLimit(3...)
                        .accessibilityIdentifier("pageTextField")
                }
                Section {
                    ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                        if let memory = byKey[key] {
                            memoryRow(memory, shown: index < page.template.capacity)
                        }
                    }
                    .onMove { source, destination in
                        var ordered = keys
                        ordered.move(fromOffsets: source, toOffset: destination)
                        page.memoryKeys = ordered + missing
                    }
                    .onDelete { offsets in
                        var ordered = keys
                        ordered.remove(atOffsets: offsets)
                        page.memoryKeys = ordered + missing
                    }
                    Button {
                        picking = true
                    } label: {
                        Label("Add photos, videos or notes", systemImage: "plus")
                    }
                    .accessibilityIdentifier("addMemories")
                } header: {
                    Text("On this page")
                } footer: {
                    Text("\(page.template.name) shows \(page.template.capacity == 1 ? "1 memory" : "up to \(page.template.capacity)"). Drag to reorder; the first ones show. Removing one here never deletes it.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        try? context.save()
                        dismiss()
                    }
                    .bold()
                }
            }
            .sheet(isPresented: $picking) {
                ScrapbookMemoryPicker(period: scrapbook.period, already: Set(keys)) { picked in
                    page.memoryKeys = keys + picked + missing
                    try? context.save()
                }
            }
            .sheet(item: $captioning) { memory in
                CaptionEditorView(memory: memory)
            }
        }
        .lightSheet()
    }

    private func templateChip(_ template: ScrapbookTemplate) -> some View {
        let isOn = page.template == template
        return Button {
            page.template = template
        } label: {
            VStack(spacing: 6) {
                Image(systemName: template.icon).font(.title3)
                Text(template.name).font(.caption.weight(.semibold))
            }
            .frame(width: 82, height: 64)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? JournalPalette.light.accent : Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func memoryRow(_ memory: PhotoMemory, shown: Bool) -> some View {
        HStack(spacing: 12) {
            AssetThumbnail(memory: memory, side: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(shown ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 2) {
                let caption = store.caption(for: memory.id).trimmingCharacters(in: .whitespacesAndNewlines)
                Text(caption.isEmpty ? memory.kindName : caption.firstLine)
                    .lineLimit(1)
                Text(shown ? (memory.takenAt?.formatted(date: .abbreviated, time: .shortened) ?? memory.kindName)
                           : "Not shown on this template")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(memory.kind == .text ? "Edit" : "Caption") { captioning = memory }
                .buttonStyle(.borderless)
        }
    }
}

/// Pick memories to put on a page: the scrapbook's period first (or everything, for a blank one),
/// newest first. Tap to select, then "Add".
struct ScrapbookMemoryPicker: View {
    let period: TripSpan?
    let already: Set<String>
    let add: ([String]) -> Void
    @Environment(MemoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: [String] = []
    @State private var showAll = false

    private var memories: [PhotoMemory] {
        let all = store.cities.flatMap(\.memories).filter { !already.contains($0.id) }
        let pool = (period != nil && !showAll) ? TripMemories.memories(in: period!, from: all) : all
        return pool.sorted { ($0.takenAt ?? .distantPast) > ($1.takenAt ?? .distantPast) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if period != nil {
                        Picker("Show", selection: $showAll) {
                            Text("This scrapbook's dates").tag(false)
                            Text("All memories").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if memories.isEmpty {
                        Text("Nothing here yet. Photos, videos and notes on your map show up here.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 24)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                        ForEach(memories) { memory in
                            cell(memory)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(selected.isEmpty ? "Add to page" : "\(selected.count) selected")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        add(selected)
                        dismiss()
                    }
                    .bold()
                    .disabled(selected.isEmpty)
                }
            }
        }
        .lightSheet()
    }

    private func cell(_ memory: PhotoMemory) -> some View {
        let order = selected.firstIndex(of: memory.id)
        return Button {
            if let order { selected.remove(at: order) } else { selected.append(memory.id) }
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { AssetThumbnail(memory: memory, side: 120) }
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if let order {
                        Text("\(order + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(JournalPalette.light.accent, in: Circle())
                            .padding(6)
                    }
                }
                .overlay { if order != nil { Rectangle().strokeBorder(JournalPalette.light.accent, lineWidth: 3) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(memory.kindName)
        .accessibilityAddTraits(order != nil ? .isSelected : [])
    }
}
