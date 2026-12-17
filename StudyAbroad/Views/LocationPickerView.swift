import MapKit
import SwiftUI

/// "Tap to change" on the New moment screen: move the map until the pin sits on the right spot.
struct LocationPickerView: View {
    let start: CLLocationCoordinate2D?
    let onPick: (CLLocationCoordinate2D) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition
    @State private var center: CLLocationCoordinate2D?
    @State private var query = ""
    @State private var notFound = false

    init(start: CLLocationCoordinate2D?, onPick: @escaping (CLLocationCoordinate2D) -> Void) {
        self.start = start
        self.onPick = onPick
        if let start {
            _position = State(initialValue: .region(MKCoordinateRegion(
                center: start, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))))
        } else {
            _position = State(initialValue: .region(MapScope.worldRegion(centeredOn: nil)))
        }
        _center = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            Map(position: $position) { UserAnnotation() }
                .mapStyle(.standard)
                .onMapCameraChange(frequency: .continuous) { context in
                    center = context.region.center
                }
                .overlay {
                    // The pin stays in the middle; the map moves under it.
                    Image(systemName: "mappin")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.tint)
                        .offset(y: -20)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .top) {
                    Text("Move the map to put the pin where it happened")
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, 10)
                }
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "Search a place, e.g. Bondi Beach")
                .onSubmit(of: .search) { Task { await search() } }
                .alert("Couldn't find \"\(query)\"", isPresented: $notFound) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text("Try another name, or move the map by hand.")
                }
                .navigationTitle("Choose place")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use this place") {
                            if let center { onPick(center) }
                            dismiss()
                        }
                        .bold()
                        .disabled(center == nil)
                    }
                }
        }
    }

    /// Jumps the map to the first Apple Maps match for what you typed (only the words and the map area are sent).
    private func search() async {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = words
        if let center {
            request.region = MKCoordinateRegion(center: center, latitudinalMeters: 200_000, longitudinalMeters: 200_000)
        }
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else {
            notFound = true
            return
        }
        let spot = item.placemark.coordinate
        position = .region(MKCoordinateRegion(center: spot, span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)))
        center = spot
    }
}
