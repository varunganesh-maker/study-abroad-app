import CoreLocation
import SwiftUI
import UniformTypeIdentifiers

/// One kraft-paper page, drawn at a fixed design size (340 × 440) and scaled to fit, so the same page
/// looks the same in the 1-page view, the 2-page spread and the small previews.
struct PageCanvas: View {
    enum Mode: Equatable {
        /// Reading. Tap a photo to open it, an empty spot to fill it.
        case view
        /// "Edit page": drag photos onto each other to swap, tap a photo for Edit photo, tap the
        /// note or title to write.
        case edit
        /// "Move photo · Pick a spot": empty spots say "Place it here"; `chosen` is the picked one.
        case pickSpot(chosen: Int?)
        /// "Fill a page": empty spots say "Add to this slot"; `chosen` is where the next photo goes.
        case fill(chosen: Int?)
        /// A small preview (no taps).
        case thumbnail
    }

    static let size = CGSize(width: 340, height: 440)
    /// The page's own coordinates (design size, before scaling), for dragging things on it.
    static let space = "scrapPage"

    let page: ScrapbookPage
    let number: Int
    let total: Int
    /// "VICTORIA / FEB 14–18"-style line; worked out from the page's photos when empty.
    var label: String = ""
    let memories: [String: PhotoMemory]
    let caption: (String) -> String
    var mode: Mode = .view
    var onTapSlot: (Int) -> Void = { _ in }
    var onDropSlot: (Int, Int) -> Void = { _, _ in }
    var onTapNote: () -> Void = {}
    var onTapTitle: () -> Void = {}
    var onStar: (() -> Void)?
    /// A map or song on the page was tapped (view: play the song; edit: options).
    var onTapExtra: (PageExtra) -> Void = { _ in }
    /// Edit page: a map or song was dragged to a new spot.
    var onMoveExtra: (PageExtra) -> Void = { _ in }

    private let photoArea = CGRect(x: 18, y: 78, width: 304, height: 290)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / Self.size.width, proxy.size.height / Self.size.height)
            // A page deleted a moment ago can still be on screen behind a sheet: draw blank paper
            // rather than read a model that's gone.
            Group {
                if page.isDeleted || page.modelContext == nil { KraftPaper() } else { canvas }
            }
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: Self.size.width * scale, height: Self.size.height * scale, alignment: .topLeading)
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
    }

    private var slots: [PageSlot] { page.slots }
    private var frames: [SlotFrame] { page.frames }
    private var interactive: Bool { mode != .thumbnail }

    private var canvas: some View {
        ZStack(alignment: .topLeading) {
            KraftPaper().zIndex(-2)
            header.zIndex(-2)
            ForEach(Array(frames.enumerated()), id: \.offset) { index, frame in
                // Empty spots sit under photos where custom/collage spots overlap.
                slotView(index: index, frame: frame)
                    .zIndex(page.slots.indices.contains(index) && memories[page.slots[index].key] != nil ? 0 : -1)
            }
            if page.layout == .photoNote { stickyNote }
            footer
            ForEach(page.extras) { extra in
                ExtraOnPage(extra: extra, points: page.keys.compactMap { memories[$0]?.coordinate },
                            editing: mode == .edit, interactive: interactive && !isPickSpot,
                            onTap: { onTapExtra(extra) }, onMove: onMoveExtra)
            }
        }
        .coordinateSpace(.named(Self.space))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }

    // MARK: Header and footer

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headerLabel.uppercased())
                .font(ScrapFont.label)
                .kerning(1.2)
                .foregroundStyle(ScrapColors.inkSoft)
                .lineLimit(1)
            Group {
                if !page.title.isEmpty {
                    Text(page.title).foregroundStyle(ScrapColors.ink)
                } else if mode == .edit {
                    Text("Add a title").foregroundStyle(ScrapColors.inkSoft.opacity(0.7))
                }
            }
            .font(ScrapFont.title(page.title.count > 22 ? 22 : 27))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentShape(Rectangle())
            .onTapGesture { if mode == .edit || mode == .view { onTapTitle() } }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .frame(width: Self.size.width, alignment: .leading)
    }

    private var headerLabel: String {
        if !label.isEmpty { return label }
        let dates = page.keys.compactMap { memories[$0]?.takenAt }.sorted()
        guard let first = dates.first, let last = dates.last else { return String(format: "Page %02d", number) }
        return TripText.dates(TripSpan(start: first, end: last))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer()
            if page.layout != .photoNote {
                noteText
                    .frame(maxWidth: 270, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { if interactive { onTapNote() } }
            }
            HStack(alignment: .bottom) {
                Text(String(format: "%02d / %02d", number, max(total, number)))
                    .font(.system(size: 11, weight: .bold).width(.expanded))
                    .foregroundStyle(ScrapColors.inkSoft)
                Spacer()
                if let onStar {
                    Button(action: onStar) {
                        Image(systemName: page.isStarred ? "star.fill" : "star")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color(hex: 0xEFC986))
                            .frame(width: 34, height: 34)
                            .background(Color(hex: 0x1C2A38), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(page.isStarred ? "Unstar page" : "Star page")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomLeading)
    }

    @ViewBuilder
    private var noteText: some View {
        if !page.note.isEmpty {
            Text(page.note)
                .font(ScrapFont.hand(page.note.count > 60 ? 17 : 22))
                .foregroundStyle(ScrapColors.ink)
                // One line when the photos reach the bottom of the page (Four polaroids), else two.
                .lineLimit(mode != .edit && frames.contains { $0.y + $0.height > 0.9 } ? 1 : 2)
                .minimumScaleFactor(0.7)
        } else if mode == .edit {
            Text("Tap to write a note on the page")
                .font(ScrapFont.hand(18))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(ScrapColors.inkSoft.opacity(0.7))
        }
    }

    /// "Photo + note": the page note on a taped sticky note beside the photo.
    private var stickyNote: some View {
        // Below and right of the photo, so it never covers the photo's caption.
        let rect = CGRect(x: photoArea.minX + photoArea.width * 0.5, y: photoArea.minY + photoArea.height * 0.72,
                          width: photoArea.width * 0.48, height: photoArea.height * 0.3)
        return ZStack(alignment: .topLeading) {
            ScrapColors.sticky
            Group {
                if page.note.isEmpty {
                    Text(mode == .edit ? "Tap to write" : "")
                        .foregroundStyle(ScrapColors.inkSoft.opacity(0.7))
                } else {
                    Text(page.note).foregroundStyle(ScrapColors.ink)
                }
            }
            .font(ScrapFont.hand(19))
            .minimumScaleFactor(0.5)
            .padding(12)
        }
        .frame(width: rect.width, height: rect.height)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        .overlay(alignment: .top) { GridTape(width: 44, height: 13, angle: 3).offset(y: -6) }
        .rotationEffect(.degrees(3))
        .offset(x: rect.minX, y: rect.minY)
        .onTapGesture { if interactive { onTapNote() } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(page.note.isEmpty ? "Page note, empty" : "Page note: \(page.note)")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Slots

    private func rect(_ frame: SlotFrame) -> CGRect {
        CGRect(x: photoArea.minX + frame.x * photoArea.width, y: photoArea.minY + frame.y * photoArea.height,
               width: frame.width * photoArea.width, height: frame.height * photoArea.height)
    }

    @ViewBuilder
    private func slotView(index: Int, frame: SlotFrame) -> some View {
        let r = rect(frame)
        let slot = index < slots.count ? slots[index] : PageSlot()
        let memory = memories[slot.key]
        Group {
            if let memory {
                ScrapPolaroid(memory: memory, caption: slot.note.isEmpty ? caption(memory.id).firstLine : slot.note.firstLine,
                              tape: index % 2 == 0, handle: mode == .edit, dimmed: isPickSpot)
            } else {
                EmptySlot(text: emptyText(slot: slot), highlighted: mode == .pickSpot(chosen: index) || mode == .fill(chosen: index))
            }
        }
        .frame(width: r.width, height: r.height)
        .rotationEffect(.degrees(memory == nil ? 0 : frame.tilt))
        .contentShape(Rectangle())
        .onTapGesture { if interactive { onTapSlot(index) } }
        .modifier(SlotDragDrop(enabled: mode == .edit, index: index, hasPhoto: memory != nil, onDrop: onDropSlot))
        .offset(x: r.minX, y: r.minY)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(memory.map { "\($0.kindName) \(index + 1)" } ?? "Empty spot \(index + 1)")
        .accessibilityAddTraits(.isButton)
    }

    private var isPickSpot: Bool {
        if case .pickSpot = mode { return true }
        return false
    }

    private func emptyText(slot: PageSlot) -> String {
        switch mode {
        case .pickSpot: "Place it here"
        case .fill, .edit, .view: "Add to this slot"
        case .thumbnail: ""
        }
    }
}

/// A map or song stuck on the page. In Edit page it can be dragged anywhere on the paper.
private struct ExtraOnPage: View {
    let extra: PageExtra
    let points: [CLLocationCoordinate2D]
    let editing: Bool
    let interactive: Bool
    let onTap: () -> Void
    let onMove: (PageExtra) -> Void
    @State private var drag: CGSize = .zero

    private var handleShift: CGSize {
        let base = PageExtraView.baseSize(extra.kind)
        return CGSize(width: base.width * (1 - extra.scale) / 2, height: base.height * (1 - extra.scale) / 2)
    }

    var body: some View {
        let size = PageCanvas.size
        PageExtraView(extra: extra, points: points, place: extra.kind == .map ? extra.title : "")
            .overlay(alignment: .topLeading) {
                if editing {
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(ScrapColors.ink)
                        .frame(width: 22, height: 22)
                        .background(Color(hex: 0xEFC986), in: Circle())
                        // Follows the corner when the thing is made bigger or smaller.
                        .offset(x: -8 + handleShift.width, y: -8 + handleShift.height)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if interactive { onTap() } }
            .gesture(editing ? DragGesture(minimumDistance: 4, coordinateSpace: .named(PageCanvas.space))
                .onChanged { drag = $0.translation }
                .onEnded { value in
                    var moved = extra
                    moved.x = extra.x + value.translation.width / size.width
                    moved.y = extra.y + value.translation.height / size.height
                    drag = .zero
                    onMove(moved.clamped)
                } : nil)
            .position(x: extra.x * size.width + drag.width, y: extra.y * size.height + drag.height)
    }
}

/// Drag a photo onto another spot to swap them (Edit page only).
private struct SlotDragDrop: ViewModifier {
    let enabled: Bool
    let index: Int
    let hasPhoto: Bool
    let onDrop: (Int, Int) -> Void

    func body(content: Content) -> some View {
        if enabled {
            content
                .draggable("scrapbook-slot:\(index)") {
                    RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.8)).frame(width: 60, height: 60)
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let item = items.first, item.hasPrefix("scrapbook-slot:"),
                          let from = Int(item.dropFirst("scrapbook-slot:".count)), from != index else { return false }
                    onDrop(from, index)
                    return true
                }
        } else {
            content
        }
    }
}

/// White polaroid with grid tape and a handwritten caption (white paper, so dark text).
struct ScrapPolaroid: View {
    let memory: PhotoMemory
    let caption: String
    var tape = true
    var handle = false
    var dimmed = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let pad = max(4, w * 0.05)
            let strip = max(16, h * 0.17)
            VStack(spacing: 0) {
                AssetThumbnail(memory: memory, width: w - pad * 2, height: h - pad - strip)
                    .overlay { if memory.isPlayable { PlayBadge(size: min(w, h) * 0.22) } }
                Text(caption.isEmpty ? " " : caption)
                    .font(ScrapFont.hand(min(20, strip * 0.62)))
                    .foregroundStyle(ScrapColors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: w - pad * 2, height: strip, alignment: .leading)
            }
            .padding([.top, .horizontal], pad)
            .frame(width: w, height: h, alignment: .top)
            .background(Color(hex: 0xFBF8F1))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
            .overlay(alignment: .top) { if tape { GridTape(width: min(70, w * 0.4), height: 14).offset(y: -7) } }
            .overlay(alignment: .topTrailing) {
                if handle {
                    Image(systemName: "circle.grid.2x2.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(ScrapColors.ink)
                        .frame(width: 24, height: 24)
                        .background(Color(hex: 0xEFC986), in: Circle())
                        .padding(pad + 4)
                        .accessibilityHidden(true)
                }
            }
            .opacity(dimmed ? 0.55 : 1)
        }
    }
}

/// Dashed empty spot: "+ Add to this slot" / "+ Place it here".
struct EmptySlot: View {
    let text: String
    var highlighted = false

    var body: some View {
        ZStack {
            (highlighted ? ScrapColors.sticky : ScrapColors.kraftShade.opacity(0.55))
            if !text.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                    Text(text).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                }
                .foregroundStyle(ScrapColors.ink)
                .padding(6)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 3)
            .strokeBorder(highlighted ? ScrapColors.ink : ScrapColors.inkSoft.opacity(0.6),
                          style: StrokeStyle(lineWidth: highlighted ? 2 : 1.2, dash: [6, 4])))
    }
}

/// Round play button on videos and voice notes.
struct PlayBadge: View {
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: size * 0.4))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: 0x1C2A38).opacity(0.85), in: Circle())
            .accessibilityHidden(true)
    }
}
