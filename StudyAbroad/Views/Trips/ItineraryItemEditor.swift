import PhotosUI
import SwiftData
import SwiftUI

/// Opens when you tap a block on the itinerary: change the plan or time, add a note, attach photos
/// (logged days), star it, or delete it. (Not drawn in Figma; uses the Add a plan card's fields.)
struct ItineraryItemEditor: View {
    @Bindable var item: ItineraryItem
    let trip: Trip
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allHighlights: [TripHighlight]
    @State private var timeText = ""
    @State private var photoItems: [PhotosPickerItem] = []

    private var isStarred: Bool {
        allHighlights.contains { $0.tripID == trip.id && $0.kind == .event && $0.key == item.id.uuidString }
    }

    var body: some View {
        JournalPage {
            EditorContent(item: item, timeText: $timeText, photoItems: $photoItems, isStarred: isStarred,
                          isLog: ItineraryMode.of(day: item.start) == .log,
                          save: save, star: toggleStar, delete: delete)
        }
        .onAppear {
            let format = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            timeText = "\(item.start.formatted(format)) – \(item.end.formatted(format))"
        }
        .onChange(of: photoItems) { _, picked in
            let ids = picked.compactMap(\.itemIdentifier)
            item.photoKeys = Array(NSOrderedSet(array: item.photoKeys + ids)) as? [String] ?? item.photoKeys
        }
    }

    private func save() {
        if let range = PlanTimeParser.parseRange(timeText, on: item.start) {
            item.start = range.start
            item.end = range.end
        }
        try? context.save()
        dismiss()
    }

    private func toggleStar() {
        if let existing = allHighlights.first(where: { $0.tripID == trip.id && $0.kind == .event && $0.key == item.id.uuidString }) {
            context.delete(existing)
        } else {
            context.insert(TripHighlight(tripID: trip.id, kind: .event, key: item.id.uuidString))
        }
        try? context.save()
    }

    private func delete() {
        for star in allHighlights where star.kind == .event && star.key == item.id.uuidString {
            context.delete(star)
        }
        context.delete(item)
        try? context.save()
        dismiss()
    }
}

private struct EditorContent: View {
    @Bindable var item: ItineraryItem
    @Binding var timeText: String
    @Binding var photoItems: [PhotosPickerItem]
    let isStarred: Bool
    let isLog: Bool
    let save: () -> Void
    let star: () -> Void
    let delete: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    JournalLabel(isLog ? "Log" : "Plan")
                    HStack {
                        Button(action: star) {
                            Label(isStarred ? "Starred" : "Star", systemImage: isStarred ? "star.fill" : "star")
                        }
                        .buttonStyle(JournalSecondaryButtonStyle())
                        Spacer()
                        Button("Done", action: save).buttonStyle(JournalPrimaryButtonStyle())
                    }
                }
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 10) {
                    JournalLabel("Time & plan")
                    row("Time") {
                        TextField("", text: $timeText).keyboardType(.numbersAndPunctuation)
                    }
                    row("Plan") { TextField("", text: $item.title) }
                    row("Place") {
                        TextField("", text: $item.placeName, prompt: Text("Optional").foregroundStyle(palette.secondary))
                    }
                }
                .padding(16)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    JournalLabel("Note")
                    TextField("", text: $item.note, prompt: Text("How was it?").foregroundStyle(palette.secondary), axis: .vertical)
                        .lineLimit(3...8)
                        .foregroundStyle(palette.text)
                        .tint(palette.accent)
                        .padding(14)
                        .background(palette.inner, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(16)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if isLog {
                    VStack(alignment: .leading, spacing: 10) {
                        JournalLabel("Photos")
                        if !item.photoKeys.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(item.photoKeys, id: \.self) { key in
                                        CoverPhoto(assetID: key, height: 90)
                                            .frame(width: 90)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .contextMenu {
                                                Button("Remove from this event", systemImage: "minus.circle") {
                                                    item.photoKeys.removeAll { $0 == key }
                                                }
                                            }
                                    }
                                }
                            }
                        }
                        PhotosPicker(selection: $photoItems, matching: .any(of: [.images, .videos]), photoLibrary: .shared()) {
                            Text("+ Add photos").foregroundStyle(palette.label).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(JournalSecondaryButtonStyle(fill: .inner))
                    }
                    .padding(16)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                Button(role: .destructive, action: delete) {
                    Text(isLog ? "Delete this event" : "Delete this plan").frame(maxWidth: .infinity)
                }
                .buttonStyle(JournalSecondaryButtonStyle())
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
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

/// "Want to go" (Figma "Itinerary · Want to go"): your saved places from For you; ＋ adds one to the
/// day you're looking at.
struct WantToGoPickerView: View {
    let onPick: (WantToGoPlace) -> Void
    @Query(sort: \WantToGoPlace.addedAt, order: .reverse) private var places: [WantToGoPlace]
    @Environment(\.journal) private var palette

    var body: some View {
        JournalPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    JournalTopBar(back: "Back", label: "Saved places")
                        .padding(10)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Want to go").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                    Text(places.isEmpty
                         ? "Nothing saved yet. Bookmark places on For you and they show up here."
                         : "Choose a saved place to add to the itinerary.")
                        .foregroundStyle(palette.secondary)
                    ForEach(places) { place in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.name)
                                    .font(.system(size: 22, weight: .semibold, design: .serif))
                                    .foregroundStyle(palette.title)
                                Text([place.city, PlaceKind.name(place.categoryRaw)].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline)
                                    .foregroundStyle(palette.secondary)
                            }
                            Spacer()
                            Button { onPick(place) } label: {
                                Image(systemName: "plus").font(.headline).foregroundStyle(palette.label).frame(width: 56, height: 56)
                                    .background(palette.inner, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add \(place.name)")
                        }
                        .padding(14)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}
