import SwiftUI

/// Draws one scrapbook page with the Field kit pieces from Varun's Figma: a journal card, a
/// "02 / Sat, Feb 15" divider, washi tape, and white polaroids with handwritten captions.
/// Memories that are gone (deleted from Photos, removed from the app, not on this phone) are skipped;
/// an empty spot shows "Add a photo".
struct ScrapbookPageView: View {
    let page: ScrapbookPage
    let number: Int
    let scrapbook: Scrapbook
    /// The page's memories that still exist, in order.
    let memories: [PhotoMemory]
    let caption: (String) -> String
    let open: (PhotoMemory) -> Void
    let edit: () -> Void
    @Environment(\.journal) private var palette

    private var shown: [PhotoMemory] { Array(memories.prefix(page.template.capacity)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if page.template != .cover {
                ScrapbookDivider(number: number, title: page.title)
            }
            switch page.template {
            case .cover: cover
            case .feature: feature
            case .polaroids: polaroids
            case .journal: journal
            }
            if !page.text.isEmpty && page.template != .journal {
                Text(page.text)
                    .font(JournalFont.handwriting)
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Templates

    /// Figma Field kit "Card": taped photo on top, serif title, "Date range · pages" underneath.
    private var cover: some View {
        VStack(alignment: .leading, spacing: 0) {
            photo(shown.first, height: 300)
                .overlay(alignment: .top) { WashiTape().offset(x: -30, y: -8) }
            VStack(alignment: .leading, spacing: 6) {
                Text(scrapbook.title.isEmpty ? "Untitled scrapbook" : scrapbook.title)
                    .font(JournalFont.cardTitle)
                    .foregroundStyle(palette.title)
                    .fixedSize(horizontal: false, vertical: true)
                if let period = scrapbook.period {
                    Text(TripText.dates(period)).foregroundStyle(palette.secondary)
                }
            }
            .padding(.top, 16)
        }
    }

    private var feature: some View {
        VStack(alignment: .leading, spacing: 10) {
            photo(shown.first, height: 340)
                .overlay(alignment: .top) { WashiTape().offset(y: -8) }
            if let memory = shown.first {
                captionLines(memory, titleFont: .system(size: 22, weight: .semibold, design: .serif))
            }
        }
    }

    private var polaroids: some View {
        let slots = max(2, min(4, shown.count))
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 18) {
            ForEach(0..<slots, id: \.self) { index in
                let memory = index < shown.count ? shown[index] : nil
                ScrapbookPolaroid(memory: memory, caption: memory.map { caption($0.id).firstLine } ?? "",
                                  tilt: [-3, 2.5, 2, -2][index], open: { if let memory { open(memory) } else { edit() } })
            }
        }
        .padding(.top, 6)
    }

    /// A note card (from the capture screen) with your own words in handwriting, and an optional photo.
    private var journal: some View {
        let note = shown.first(where: \.isNote)
        let photoMemory = shown.first { !$0.isNote }
        return VStack(alignment: .leading, spacing: 14) {
            if let note {
                AssetThumbnail(memory: note, width: 320, height: 150)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onTapGesture { open(note) }
                    .accessibilityLabel(note.kindName)
                    .accessibilityAddTraits(.isButton)
            }
            Text(page.text.isEmpty ? "Write something about this day." : page.text)
                .font(JournalFont.handwriting)
                .foregroundStyle(page.text.isEmpty ? palette.secondary : palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture(perform: edit)
            if let photoMemory {
                ScrapbookPolaroid(memory: photoMemory, caption: caption(photoMemory.id).firstLine, tilt: 2,
                                  open: { open(photoMemory) })
                    .frame(maxWidth: 200)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else if note == nil {
                emptySpot(height: 150)
            }
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private func photo(_ memory: PhotoMemory?, height: CGFloat) -> some View {
        if let memory {
            AssetThumbnail(memory: memory, width: 340, height: height)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipped()
                .overlay { if memory.isPlayable { PlayBadge() } }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { open(memory) }
                .accessibilityLabel(memory.kindName)
                .accessibilityAddTraits(.isButton)
        } else {
            emptySpot(height: height)
        }
    }

    private func emptySpot(height: CGFloat) -> some View {
        Button(action: edit) {
            Label("Add a photo", systemImage: "plus")
                .font(.headline)
                .foregroundStyle(palette.text)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(palette.inner, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.secondary, style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
        }
        .buttonStyle(.plain)
    }

    private func captionLines(_ memory: PhotoMemory, titleFont: Font) -> some View {
        let text = caption(memory.id).trimmingCharacters(in: .whitespacesAndNewlines)
        let title = text.firstLine
        let rest = text.dropFirst(title.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 4) {
            JournalLabel([memory.takenAt?.formatted(.dateTime.month(.abbreviated).day()), memory.kindName]
                .compactMap { $0 }.joined(separator: " · "))
            if !title.isEmpty {
                Text(title).font(titleFont).foregroundStyle(palette.title).fixedSize(horizontal: false, vertical: true)
            }
            if !rest.isEmpty {
                Text(rest).font(.subheadline).foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

}

/// Field kit "Divider": "02 / Great Ocean Road" on a sea-glass card (dark, so light text in both themes).
private struct ScrapbookDivider: View {
    let number: Int
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            Text(String(format: "%02d", number))
            Text("/").opacity(0.7)
            Text(title.isEmpty ? "Page \(number)" : title).lineLimit(1)
        }
        .font(.system(size: 22, weight: .semibold, design: .serif))
        .foregroundStyle(Color(hex: 0xF4EBDA))
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x283E42), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// White polaroid with a tab of tape and a handwritten caption underneath (as in Moments), slightly tilted.
/// White paper, so its caption is dark text in both themes.
struct ScrapbookPolaroid: View {
    let memory: PhotoMemory?
    let caption: String
    var tilt: Double = 0
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let memory {
                    AssetThumbnail(memory: memory, width: 150, height: 150)
                        .overlay { if memory.isPlayable { PlayBadge() } }
                } else {
                    Color(hex: 0xE9EAE7).overlay(Image(systemName: "plus").font(.title2).foregroundStyle(Color(hex: 0x4A5560)))
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .clipped()
            Text(caption.isEmpty ? " " : caption)
                .font(.system(size: 15, design: .serif).italic())
                .foregroundStyle(Color(hex: 0x142235))
                .lineLimit(1)
        }
        .padding(8)
        .background(Color.white)
        .overlay(alignment: .top) {
            Rectangle().fill(Color(hex: 0xC9C4BA).opacity(0.9)).frame(width: 30, height: 16).offset(y: -8)
        }
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        .rotationEffect(.degrees(tilt))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(memory.map { [$0.kindName, caption].filter { !$0.isEmpty }.joined(separator: ", ") } ?? "Add a photo")
        .accessibilityAddTraits(.isButton)
    }
}

/// Round play button on videos and voice notes.
private struct PlayBadge: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.title3)
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color(hex: 0x1C2A38).opacity(0.85), in: Circle())
            .accessibilityHidden(true)
    }
}

extension String {
    /// The first line, without spaces around it ("Blue hour, Flinders" from a two-line caption).
    var firstLine: String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix { !$0.isNewline })
    }
}
