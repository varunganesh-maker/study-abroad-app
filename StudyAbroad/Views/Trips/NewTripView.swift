import MapKit
import PhotosUI
import SwiftData
import SwiftUI

/// "New trip" (Figma "New trip", page "Trips"): cover photo, name, places, dates, companions, legs.
struct NewTripView: View {
    /// Called with the new trip after it's saved, so the list can open it.
    var onCreate: (Trip) -> Void = { _ in }
    /// Filled in when you come from the "Start a trip?" card: the city's name and a first leg.
    var prefillName = ""
    var prefillLeg: LegDraft?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage(JournalSettings.coverStyleKey) private var defaultCoverRaw = Trip.CoverStyle.photoAndMap.rawValue

    @State private var name = ""
    @State private var places = ""
    @State private var start = Calendar.current.startOfDay(for: .now)
    @State private var end = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: .now)) ?? .now
    @State private var companions = ""
    @State private var coverID = ""
    @State private var coverItem: PhotosPickerItem?
    @State private var legs: [LegDraft] = []
    @State private var addingLeg = false
    @State private var didPrefill = false

    var body: some View {
        JournalPage {
            NewTripForm(name: $name, places: $places, start: $start, end: $end, companions: $companions,
                 coverID: coverID, coverItem: $coverItem, legs: $legs, addLeg: { addingLeg = true },
                 cancel: { dismiss() }, create: create)
        }
        .onAppear {
            guard !didPrefill else { return }
            didPrefill = true
            if name.isEmpty { name = prefillName }
            if let leg = prefillLeg, legs.isEmpty {
                legs = [leg]
                places = leg.name
                start = Calendar.current.startOfDay(for: leg.start)
                end = max(start, leg.end)
            }
        }
        .onChange(of: coverItem) { _, item in
            if let id = item?.itemIdentifier { coverID = id }
        }
        .onChange(of: start) { _, newStart in
            if end < newStart { end = newStart }
        }
        .sheet(isPresented: $addingLeg) {
            AddLegView(tripStart: start, tripEnd: end, after: legs.last) { legs.append($0) }
        }
    }

    private func create() {
        let trip = Trip(name: name.trimmingCharacters(in: .whitespacesAndNewlines), startDate: start, endDate: end)
        trip.placesText = places.trimmingCharacters(in: .whitespacesAndNewlines)
        trip.companions = companions.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        trip.coverAssetID = coverID
        trip.coverStyleRaw = Trip.CoverStyle(rawValue: defaultCoverRaw)?.rawValue ?? Trip.CoverStyle.photoAndMap.rawValue
        context.insert(trip)
        for (index, draft) in legs.enumerated() {
            let leg = TripLeg(tripID: trip.id, order: index, name: draft.name, coordinate: draft.coordinate,
                              startDate: draft.start, endDate: draft.end)
            leg.region = draft.region
            leg.country = draft.country
            leg.countryCode = draft.countryCode
            leg.isStop = draft.isStop
            context.insert(leg)
        }
        try? context.save()
        onCreate(trip)
        dismiss()
    }
}

/// A leg that isn't saved yet.
struct LegDraft: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var region: String
    var country: String
    var countryCode: String
    var coordinate: CLLocationCoordinate2D
    var start: Date
    var end: Date
    var isStop: Bool

    static func == (a: LegDraft, b: LegDraft) -> Bool { a.id == b.id && a.name == b.name && a.start == b.start && a.end == b.end }

    /// "Feb 14–15 · City" / "Feb 16–18 · Road-trip stop".
    var subtitle: String {
        "\(TripText.dates(TripSpan(start: start, end: end))) · \(isStop ? "Road-trip stop" : "City")"
    }
}

private struct NewTripForm: View {
    @Binding var name: String
    @Binding var places: String
    @Binding var start: Date
    @Binding var end: Date
    @Binding var companions: String
    let coverID: String
    @Binding var coverItem: PhotosPickerItem?
    @Binding var legs: [LegDraft]
    let addLeg: () -> Void
    let cancel: () -> Void
    let create: () -> Void
    @Environment(\.journal) private var palette
    @State private var dragging: UUID?

    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Label between the buttons (never under them), as in JournalTopBar.
                HStack(spacing: 8) {
                    Button(action: cancel) {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left").font(.subheadline.weight(.semibold))
                            Text("Trips")
                        }
                    }
                    .buttonStyle(JournalSecondaryButtonStyle())
                    .fixedSize()
                    JournalLabel("New journal entry")
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                    Button("Create trip", action: create)
                        .buttonStyle(JournalPrimaryButtonStyle())
                        .disabled(!canCreate)
                        .opacity(canCreate ? 1 : 0.5)
                        .accessibilityIdentifier("createTrip")
                        .fixedSize()
                }
                Text("New trip").font(JournalFont.pageTitle).foregroundStyle(palette.title)

                CoverPhoto(assetID: coverID, height: 140)
                    .overlay(alignment: .top) { WashiTape().offset(x: 20, y: 10) }
                    .overlay(alignment: .bottomLeading) {
                        PhotosPicker(selection: $coverItem, matching: .images, photoLibrary: .shared()) {
                            Text(coverID.isEmpty ? "Choose cover photo" : "Change cover photo")
                                .font(.headline)
                                .foregroundStyle(Color(hex: 0xF4EBDA))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 50)
                                .background(Color(hex: 0x1C2A38), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .padding(16)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                field("Trip name") {
                    TextField("", text: $name, prompt: prompt("Melbourne & Great Ocean Road"))
                        .accessibilityIdentifier("tripName")
                }
                field("Places") {
                    TextField("", text: $places, prompt: prompt("Melbourne, Torquay, Port Campbell"))
                }
                field("Trip dates") {
                    HStack(spacing: 8) {
                        DatePicker("From", selection: $start, displayedComponents: .date).labelsHidden()
                        Image(systemName: "arrow.right").foregroundStyle(palette.secondary)
                        DatePicker("To", selection: $end, in: start..., displayedComponents: .date).labelsHidden()
                        Spacer(minLength: 0)
                    }
                }
                field("Companions") {
                    TextField("", text: $companions, prompt: prompt("+ Add names · sharing coming later"))
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("Legs").font(JournalFont.sectionTitle).foregroundStyle(palette.title)
                    Spacer()
                    if legs.count > 1 {
                        Text("Hold grip to reorder").font(.footnote).foregroundStyle(palette.secondary)
                    }
                }
                .padding(.top, 14)

                ForEach(legs) { leg in
                    legRow(leg)
                }

                Button(action: addLeg) {
                    Text("+ Add leg").foregroundStyle(palette.label).frame(maxWidth: .infinity)
                }
                .buttonStyle(JournalSecondaryButtonStyle())
                .accessibilityIdentifier("addLeg")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func prompt(_ text: String) -> Text {
        Text(text).foregroundStyle(palette.secondary)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            JournalLabel(label)
            content()
                .foregroundStyle(palette.text)
                .tint(palette.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.top, 8)
    }

    private func legRow(_ leg: LegDraft) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "line.3.horizontal")
                .font(.headline)
                .foregroundStyle(palette.label)
                .frame(width: 28, height: 44)
                .contentShape(Rectangle())
                .draggable(leg.id.uuidString)
                .accessibilityLabel("Reorder \(leg.name)")
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.name).font(.headline).foregroundStyle(palette.text)
                Text(leg.subtitle).font(.caption).foregroundStyle(palette.secondary)
            }
            Spacer()
            Button {
                legs.removeAll { $0.id == leg.id }
            } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(palette.text).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Remove \(leg.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let id = UUID(uuidString: raw),
                  let from = legs.firstIndex(where: { $0.id == id }),
                  let to = legs.firstIndex(where: { $0.id == leg.id }), from != to else { return false }
            withAnimation { legs.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to) }
            return true
        }
    }
}

/// "+ Add leg": find a city or stop with Apple Maps, pick its days, City or Road-trip stop.
/// (Not drawn in Figma; uses the New trip page's fields.)
struct AddLegView: View {
    let tripStart: Date
    let tripEnd: Date
    let after: LegDraft?
    let onAdd: (LegDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var isStop = false
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        JournalPage {
            AddLegForm(query: $query, start: $start, end: $end, isStop: $isStop, tripStart: tripStart, tripEnd: tripEnd,
                       searching: searching, error: error, cancel: { dismiss() }, add: { Task { await add() } })
        }
        .onAppear {
            start = after.map { $0.end } ?? tripStart
            end = max(start, tripEnd)
        }
        .onChange(of: start) { _, newStart in
            if end < newStart { end = newStart }
        }
    }

    private func add() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        error = nil
        defer { searching = false }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else {
            error = "Couldn't find \"\(text)\" on Apple Maps. Try adding the state or country."
            return
        }
        let placemark = item.placemark
        let shortName = item.name ?? placemark.locality ?? text
        onAdd(LegDraft(name: shortName, region: placemark.administrativeArea ?? "", country: placemark.country ?? "",
                       countryCode: placemark.isoCountryCode ?? "", coordinate: placemark.coordinate,
                       start: start, end: end, isStop: isStop))
        dismiss()
    }
}

private struct AddLegForm: View {
    @Binding var query: String
    @Binding var start: Date
    @Binding var end: Date
    @Binding var isStop: Bool
    let tripStart: Date
    let tripEnd: Date
    let searching: Bool
    let error: String?
    let cancel: () -> Void
    let add: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button("Cancel", action: cancel).buttonStyle(JournalSecondaryButtonStyle()).fixedSize()
                    JournalLabel("New leg")
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                    Button(searching ? "Finding…" : "Add leg", action: add)
                        .buttonStyle(JournalPrimaryButtonStyle())
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                        .fixedSize()
                }
                .padding(.top, 16)
                Text("Add leg").font(JournalFont.pageTitle).foregroundStyle(palette.title)

                JournalLabel("Place").padding(.top, 8)
                TextField("", text: $query, prompt: Text("Melbourne, or Twelve Apostles").foregroundStyle(palette.secondary))
                    .foregroundStyle(palette.text)
                    .tint(palette.accent)
                    .submitLabel(.done)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if let error {
                    Text(error).font(.footnote).foregroundStyle(palette.text)
                }

                JournalLabel("Days").padding(.top, 8)
                HStack(spacing: 8) {
                    DatePicker("From", selection: $start, in: tripStart...max(tripStart, tripEnd), displayedComponents: .date)
                        .labelsHidden()
                    Image(systemName: "arrow.right").foregroundStyle(palette.secondary)
                    DatePicker("To", selection: $end, in: start...max(start, tripEnd), displayedComponents: .date)
                        .labelsHidden()
                    Spacer(minLength: 0)
                }
                .tint(palette.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                JournalLabel("Kind").padding(.top, 8)
                HStack(spacing: 4) {
                    kind("City", stop: false)
                    kind("Road-trip stop", stop: true)
                }
                .padding(4)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(.horizontal, 20)
        }
    }

    private func kind(_ title: String, stop: Bool) -> some View {
        let isOn = isStop == stop
        return Button { isStop = stop } label: {
            Text(title)
                .font(.headline)
                .foregroundStyle(isOn ? palette.onAccent : palette.text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isOn ? palette.accent : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
