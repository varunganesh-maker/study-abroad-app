import MapKit
import SwiftUI

/// A trip's cover: the cover photo, a map of the route, or the photo with a small route map in the
/// corner (Figma "Trip page · Live", "· Photo only", "· Map only").
struct TripCoverView: View {
    let style: Trip.CoverStyle
    let coverAssetID: String
    let legs: [TripLeg]
    var height: CGFloat = 260
    /// The small caps line on the mini map, e.g. "VICTORIA, AU".
    var mapCaption: String = ""
    /// The trip's days: with no cover picked, the first photo from them is used.
    var span: TripSpan? = nil

    var body: some View {
        Group {
            switch style {
            case .photo:
                CoverPhoto(assetID: coverAssetID, height: height, span: span)
            case .map:
                RouteMap(legs: legs)
            case .photoAndMap:
                CoverPhoto(assetID: coverAssetID, height: height, span: span)
                    .overlay(alignment: .bottomTrailing) {
                        if !legs.isEmpty {
                            RouteMap(legs: legs, caption: mapCaption)
                                .frame(width: 168, height: 86)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color(hex: 0xEFC986).opacity(0.8), lineWidth: 1))
                                .padding(16)
                        }
                    }
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

/// The cover photo from the camera roll (a pointer, never a copy). With none picked, uses the first
/// photo from the trip's days (when `span` is given), else shows a quiet placeholder.
struct CoverPhoto: View {
    let assetID: String
    var height: CGFloat
    var span: TripSpan? = nil
    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(MemoryStore.self) private var store

    private var shownID: String {
        guard assetID.isEmpty, let span else { return assetID }
        let photos = store.cities.flatMap(\.memories).filter(\.isPhoto)
        return TripMemories.memories(in: span, from: photos).first?.id ?? ""
    }

    var body: some View {
        ZStack {
            Color(hex: 0x2A3D49)
            if let image {
                // Filled photos spill past the frame; clipping hides the spill but it would still
                // catch taps meant for the buttons above it.
                Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false)
            } else if shownID.isEmpty {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(Color(hex: 0xB4BEC6))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .contentShape(Rectangle())
        .task(id: shownID) {
            let assetID = shownID
            guard !assetID.isEmpty else { image = nil; return }
            image = await PhotoLoader.shared.image(
                for: assetID, targetSize: CGSize(width: 400 * displayScale, height: height * displayScale))
        }
        .accessibilityLabel("Cover photo")
    }
}

/// A dark map with the trip's legs joined by a dashed line, gold dots on each stop.
struct RouteMap: View {
    let legs: [TripLeg]
    var caption: String = ""

    private var points: [CLLocationCoordinate2D] {
        legs.sorted { $0.order < $1.order }.map(\.coordinate).filter { CapturePlacement.isUsable($0) }
    }

    var body: some View {
        Map(initialPosition: position, interactionModes: []) {
            if points.count > 1 {
                MapPolyline(coordinates: points)
                    .stroke(Color(hex: 0xF4EBDA), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                Annotation("", coordinate: point) {
                    Circle().fill(Color(hex: 0xEFC986)).frame(width: 9, height: 9)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .environment(\.colorScheme, .dark)
        .overlay(alignment: .bottomLeading) {
            if !caption.isEmpty {
                Text(caption.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 2)
                    .padding(8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Route map")
    }

    private var position: MapCameraPosition {
        guard let first = points.first else { return .automatic }
        if points.count == 1 {
            return .region(MKCoordinateRegion(center: first, latitudinalMeters: 60_000, longitudinalMeters: 60_000))
        }
        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2,
                                            longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.6, 0.3),
                                    longitudeDelta: max((lons.max()! - lons.min()!) * 1.6, 0.3))
        return .region(MKCoordinateRegion(center: center, span: span))
    }
}

/// "Trip cover" page: pick photo + route map, photo only or map only.
struct TripCoverOptionsView: View {
    @Bindable var trip: Trip
    let legs: [TripLeg]
    @Environment(\.journal) private var palette

    var body: some View {
        JournalPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    JournalTopBar(back: "Back", label: "Cover style")
                        .padding(10)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text("Trip cover").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                    Text("Set the cover for this trip.").foregroundStyle(palette.secondary)
                    ForEach(Trip.CoverStyle.allCases, id: \.self) { style in
                        option(style)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
        }
    }

    private func option(_ style: Trip.CoverStyle) -> some View {
        let selected = trip.coverStyle == style
        return Button {
            trip.coverStyle = style
        } label: {
            HStack(spacing: 14) {
                TripCoverView(style: style, coverAssetID: trip.coverAssetID, legs: legs, height: 110, span: trip.span)
                    .frame(width: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(style.label)
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.title)
                    Text(selected ? "Current cover" : style.blurb)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? palette.accent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension Trip.CoverStyle {
    var blurb: String {
        switch self {
        case .photoAndMap: "Photo with your route on top"
        case .photo: "A full-bleed photo"
        case .map: "Focus on the route"
        }
    }
}
