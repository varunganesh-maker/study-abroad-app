import SwiftData
import SwiftUI

/// Figma "18 · Add note · Trip match" and "19 · Write a note": attach a note to a photo/video or put
/// it on the page. Offers notes you already wrote that match (the photo's caption, a note from that
/// spot and day, the recap of a place you rated there), or write a new one on lined paper.
struct AddNoteView: View {
    let book: Scrapbook
    @Bindable var page: ScrapbookPage
    let pageNumber: Int
    /// The photo it starts attached to (nil = pick; starts "On the page" when the page has no photos).
    let slot: Int?
    let backTitle: String
    /// Opened by tapping the page's own note: start on "On the page".
    var startOnPage = false

    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Visit> { $0.recap != "" }) private var visits: [Visit]
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
    @State private var attach = true
    @State private var chosenSlot: Int?
    @State private var chosenSuggestion: String?
    @State private var writing = false
    @State private var text = ""
    @State private var started = false

    private var palette: JournalPalette { JournalSettings.palette(themeRaw) }

    var body: some View {
        let byKey = ScrapbookMemories.byKey(store)
        let filled = page.slots.enumerated().filter { byKey[$0.element.key] != nil }.map(\.offset)
        let target = attach ? (chosenSlot ?? filled.first) : nil
        let suggestions = suggestions(byKey: byKey, filled: filled, target: target)
        ScrapScreen {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrapTopBar(back: writing ? "Add note" : backTitle,
                                    label: String(format: "Page %02d · Notes", pageNumber),
                                    onBack: { if writing { writing = false } else { dismiss() } })
                        ScrapHeading(title: writing ? "Write a note" : "Add note",
                                     subtitle: writing ? "A little detail you'll want to remember." : "Attach a note to media or leave it on the page.")
                        toggle(hasPhotos: !filled.isEmpty)
                        if attach, filled.count > 1 {
                            photoChoices(filled, byKey: byKey, selected: target)
                        }
                        if writing {
                            LinedPaper(label: paperLabel(target: target, byKey: byKey), text: $text)
                            Text(target.map { "This will be attached to \(name(of: $0, byKey: byKey)) on page \(pageNumber)." }
                                 ?? "This will appear as a standalone note on page \(pageNumber).")
                                .foregroundStyle(palette.secondary)
                            if !currentNote(target).isEmpty {
                                Button("Remove this note", role: .destructive) { save("", target: target) }
                                    .font(.subheadline)
                            }
                        } else {
                            if let target, let memory = byKey[page.slots[target].key], filled.count == 1 {
                                SelectedMediaCard(memory: memory, title: name(of: target, byKey: byKey),
                                                  detail: "Page \(pageNumber)  ·  \(memory.kindName)")
                            }
                            if !suggestions.isEmpty {
                                HStack(spacing: 6) {
                                    Image(systemName: "sparkle").font(.caption)
                                    JournalLabel(book.tripID.isEmpty ? "Matched from your notes" : "Matched from your trip")
                                }
                                .foregroundStyle(palette.label)
                                ForEach(suggestions) { suggestion in
                                    SuggestionCard(suggestion: suggestion, selected: chosenSuggestion == suggestion.id)
                                        .onTapGesture { chosenSuggestion = suggestion.id }
                                }
                            } else {
                                ScrapHint(text: "No notes from here yet. Write a new one.")
                            }
                            Button {
                                text = currentNote(target)
                                writing = true
                            } label: {
                                Text(currentNote(target).isEmpty ? "Write new" : "Edit your note").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(JournalSecondaryButtonStyle())
                            .accessibilityIdentifier("writeNote")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                if writing {
                    ScrapBottomButton(title: "Save note", arrow: false) { save(text, target: target) }
                } else if let pick = suggestions.first(where: { $0.id == chosenSuggestion }) {
                    ScrapBottomButton(title: "Use my note", arrow: false) { save(pick.text, target: target) }
                } else {
                    // With suggestions, picking one turns this into "Use my note" ("Write new" is above).
                    ScrapBottomButton(title: suggestions.isEmpty ? "Write a note" : "Pick a note above",
                                      enabled: suggestions.isEmpty) {
                        text = currentNote(target)
                        writing = true
                    }
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            let hasPhotos = page.slots.contains { byKey[$0.key] != nil }
            // Opened on a page that already has a page note (and no photo picked): edit that note.
            attach = !startOnPage && (slot != nil || (hasPhotos && page.note.isEmpty))
            chosenSlot = slot
        }
        // Switching photo or "On the page" while writing loads that note, so one note's text is
        // never saved onto another.
        .onChange(of: attach) { _, _ in reloadIfWriting() }
        .onChange(of: chosenSlot) { _, _ in reloadIfWriting() }
    }

    private func reloadIfWriting() {
        guard writing else { return }
        let byKey = ScrapbookMemories.byKey(store)
        let firstFilled = page.slots.firstIndex { byKey[$0.key] != nil }
        text = currentNote(attach ? (chosenSlot ?? firstFilled) : nil)
    }

    // MARK: Pieces

    private func toggle(hasPhotos: Bool) -> some View {
        HStack(spacing: 10) {
            segment("Attach to photo / video", on: attach, enabled: hasPhotos) { attach = true; chosenSuggestion = nil }
            segment("On the page", on: !attach, enabled: true) { attach = false; chosenSuggestion = nil }
        }
    }

    private func segment(_ title: String, on: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(on ? palette.onAccent : palette.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? palette.accent : palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func photoChoices(_ filled: [Int], byKey: [String: PhotoMemory], selected: Int?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(filled, id: \.self) { index in
                    if let memory = byKey[page.slots[index].key] {
                        Button {
                            chosenSlot = index
                            chosenSuggestion = nil
                        } label: {
                            AssetThumbnail(memory: memory, width: 76, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(selected == index ? palette.accent : .clear, lineWidth: 2.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(memory.kindName) \(index + 1)")
                        .accessibilityAddTraits(selected == index ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func name(of slot: Int, byKey: [String: PhotoMemory]) -> String {
        guard page.slots.indices.contains(slot), let memory = byKey[page.slots[slot].key] else { return "this photo" }
        let caption = store.caption(for: memory.id).firstLine
        return caption.isEmpty ? "this \(memory.kindName.lowercased())" : caption
    }

    private func paperLabel(target: Int?, byKey: [String: PhotoMemory]) -> String {
        let place = page.title.isEmpty ? "Page \(pageNumber)" : page.title
        return target == nil ? "Page note  /  \(place)" : "Note on  /  \(name(of: target!, byKey: byKey))"
    }

    private func currentNote(_ target: Int?) -> String {
        guard let target else { return page.note }
        return page.slots.indices.contains(target) ? page.slots[target].note : ""
    }

    private func suggestions(byKey: [String: PhotoMemory], filled: [Int], target: Int?) -> [NoteMatcher.Suggestion] {
        let memories = target.map { [$0] } ?? filled
        let notes = store.cities.flatMap(\.memories).filter { $0.kind == .text }.map { (memory: $0, text: store.caption(for: $0.id)) }
        let places = visits.map {
            NoteMatcher.Place(name: $0.placeName.isEmpty ? ($0.area ?? "A place you rated") : $0.placeName,
                              coordinate: $0.coordinate, arrival: $0.arrival, recap: $0.recap)
        }
        var seen = Set<String>()
        return memories.compactMap { index -> [NoteMatcher.Suggestion]? in
            guard page.slots.indices.contains(index), let memory = byKey[page.slots[index].key] else { return nil }
            return NoteMatcher.suggestions(for: memory, caption: store.caption(for: memory.id), notes: notes, places: places)
        }
        .flatMap { $0 }
        .filter { seen.insert($0.text).inserted }
    }

    private func save(_ value: String, target: Int?) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let target {
            var slots = page.slots
            guard slots.indices.contains(target) else { return }
            slots[target].note = trimmed
            page.slots = slots
        } else {
            page.note = trimmed
        }
        try? context.save()
        dismiss()
    }
}

/// "First tram / Page 2 · Photo" card.
private struct SelectedMediaCard: View {
    let memory: PhotoMemory
    let title: String
    let detail: String
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(spacing: 14) {
            AssetThumbnail(memory: memory, width: 72, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(palette.text).lineLimit(1)
                Text(detail).font(.subheadline).foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A matched note on kraft paper with a strip of tape (dark ink on light paper).
private struct SuggestionCard: View {
    let suggestion: NoteMatcher.Suggestion
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !suggestion.title.isEmpty {
                Text(suggestion.title).font(ScrapFont.title(24)).foregroundStyle(ScrapColors.ink).lineLimit(2)
            }
            Text(suggestion.label.uppercased()).font(ScrapFont.label).kerning(1.2).foregroundStyle(ScrapColors.inkSoft)
            if !suggestion.body.isEmpty {
                Text(suggestion.body).font(ScrapFont.hand(22)).foregroundStyle(ScrapColors.ink).lineLimit(4)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KraftPaper())
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selected ? Color(hex: 0xEFC986) : .clear, lineWidth: 3))
        .overlay(alignment: .topTrailing) { GridTape(width: 70, height: 18, angle: 4).offset(x: -60, y: -6) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Lined kraft paper with a handwriting text box (Figma "Write a note").
private struct LinedPaper: View {
    let label: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label.uppercased()).font(ScrapFont.label).kerning(1.2).foregroundStyle(ScrapColors.inkSoft).lineLimit(1)
            TextEditor(text: $text)
                .font(ScrapFont.hand(26))
                .foregroundStyle(ScrapColors.ink)
                .scrollContentBackground(.hidden)
                .background(alignment: .top) {
                    VStack(spacing: 0) {
                        ForEach(0..<6, id: \.self) { _ in
                            Spacer().frame(height: 38)
                            Rectangle().fill(ScrapColors.inkSoft.opacity(0.35)).frame(height: 1)
                        }
                    }
                }
                .frame(minHeight: 230)
                .accessibilityLabel("Note")
                .accessibilityIdentifier("noteText")
        }
        .padding(18)
        .background(KraftPaper())
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(alignment: .top) { GridTape(width: 90, height: 20, angle: -3).offset(y: -8) }
    }
}
