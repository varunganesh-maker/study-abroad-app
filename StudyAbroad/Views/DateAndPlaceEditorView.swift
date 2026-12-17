import MapKit
import SwiftUI

/// "Set date & place" (••• in the memory viewer): fix when and where a photo or video happened.
/// Made for camcorder clips, which land in the camera roll with the import date and no location,
/// but works for any memory. Photos itself is never changed: the app keeps your date and place.
struct DateAndPlaceEditorView: View {
    let memory: PhotoMemory
    @Environment(MemoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var place: CLLocationCoordinate2D
    @State private var placeName: String?
    @State private var choosingPlace = false
    @State private var confirmingReset = false

    init(memory: PhotoMemory) {
        self.memory = memory
        _date = State(initialValue: memory.takenAt ?? .now)
        _place = State(initialValue: memory.coordinate)
    }

    private var noun: String {
        switch memory.kind {
        case .video: "video"
        case .photo: "photo"
        case .text, .voice: "note"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !memory.isNote {
                    Section {
                        AssetThumbnail(memory: memory, width: 110, height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                }

                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now.addingTimeInterval(86_400),
                               displayedComponents: [.date, .hourAndMinute])
                        .accessibilityIdentifier("memoryDatePicker")
                } header: {
                    Text("When")
                } footer: {
                    Text("This moves the \(noun) to the right day in your cities, trips and scrapbooks.")
                }

                Section {
                    Button { choosingPlace = true } label: {
                        HStack(spacing: 12) {
                            Map(initialPosition: region, interactionModes: []) {
                                Marker("", coordinate: place)
                            }
                            .id("\(place.latitude),\(place.longitude)")
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .allowsHitTesting(false)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(placeName ?? "Finding the name…")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                Text("Change place")
                                    .font(.subheadline)
                                    .foregroundStyle(.tint)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("changePlace")
                } header: {
                    Text("Where")
                }

                if store.hasHandSetDateOrPlace(memory.id) {
                    Section {
                        Button("Use the date and place from Photos", role: .destructive) {
                            confirmingReset = true
                        }
                    }
                }
            }
            .navigationTitle("Date & place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.setDateAndPlace(for: memory.id, date: date, coordinate: place)
                        dismiss()
                    }
                    .bold()
                    .accessibilityIdentifier("saveDateAndPlace")
                }
            }
            .sheet(isPresented: $choosingPlace) {
                LocationPickerView(start: place) { picked in place = picked }
                    .lightSheet()
            }
            .confirmationDialog("Go back to Photos' date and place?", isPresented: $confirmingReset,
                                titleVisibility: .visible) {
                Button("Use Photos' date and place", role: .destructive) {
                    store.resetDateAndPlace(for: memory.id)
                    dismiss()
                }
            } message: {
                Text("Your hand-set date and place for this \(noun) will be forgotten.")
            }
            .task(id: "\(place.latitude),\(place.longitude)") {
                placeName = nil
                let found = await PlaceNamer.lookUp(place)
                guard !Task.isCancelled else { return }
                placeName = [found.name, found.city].compactMap { $0 }.uniqued().joined(separator: ", ")
                if placeName?.isEmpty != false {
                    placeName = String(format: "%.4f, %.4f", place.latitude, place.longitude)
                }
            }
        }
        .lightSheet()
    }

    private var region: MapCameraPosition {
        .region(MKCoordinateRegion(center: place, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
    }
}

private extension Array where Element == String {
    /// "Bondi Beach, Sydney", but never "Sydney, Sydney".
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}
