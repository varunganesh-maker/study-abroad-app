import SwiftUI

/// The scrapbook look from Varun's Figma "Scrapbook" frames: kraft-paper pages on the journal
/// background, white polaroids with grid tape, handwritten captions.
/// Contrast rule: kraft paper and polaroids are light, so everything on them is dark ink, in both
/// journal themes. The screens around them use the journal palette.
enum ScrapColors {
    /// Kraft paper.
    static let kraft = Color(hex: 0xE9D6B2)
    /// The slightly darker paper of an empty slot or the second page tone.
    static let kraftShade = Color(hex: 0xDCC59C)
    /// Sticky note paper.
    static let sticky = Color(hex: 0xF4E8CC)
    /// Dark ink for text on paper.
    static let ink = Color(hex: 0x2B2118)
    /// Small caps labels on paper.
    static let inkSoft = Color(hex: 0x4E3F31)

    static let kraftRGB = JournalPalette.rgb(0xE9D6B2)
    static let stickyRGB = JournalPalette.rgb(0xF4E8CC)
    static let inkRGB = JournalPalette.rgb(0x2B2118)
    static let inkSoftRGB = JournalPalette.rgb(0x4E3F31)
}

enum ScrapFont {
    /// Handwriting (Snell Roundhand ships with iOS).
    static func hand(_ size: CGFloat) -> Font { .custom("SnellRoundhand", size: size) }
    /// Page titles on paper ("The long way round").
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    /// Small caps labels on paper ("VICTORIA / FEB 14–18").
    static let label = Font.system(size: 10, weight: .bold).width(.expanded)
}

/// Kraft paper: the paper colour with a few soft fibres, the same every time it's drawn.
struct KraftPaper: View {
    var body: some View {
        ScrapColors.kraft
            .overlay {
                Canvas { context, size in
                    var seed: UInt64 = 0x5EED
                    func next() -> Double {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        return Double(seed >> 33) / Double(1 << 31)
                    }
                    for _ in 0..<70 {
                        let x = next() * size.width, y = next() * size.height
                        let length = 6 + next() * 18, angle = next() * .pi
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x + cos(angle) * length, y: y + sin(angle) * length))
                        context.stroke(path, with: .color(ScrapColors.inkSoft.opacity(0.07)), lineWidth: 1)
                    }
                }
            }
            .accessibilityHidden(true)
    }
}

/// Grid washi tape strip, sized for scrapbook pages.
struct GridTape: View {
    var width: CGFloat = 54
    var height: CGFloat = 16
    var angle: Double = -4

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0xF1EEE6).opacity(0.92)))
            let lines = Color(hex: 0x8F8676).opacity(0.75)
            var x = size.width / 7
            while x < size.width {
                context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                               with: .color(lines), lineWidth: 0.8)
                x += size.width / 7
            }
            for y in [size.height / 3, size.height * 2 / 3] {
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                               with: .color(lines), lineWidth: 0.8)
            }
        }
        .frame(width: width, height: height)
        .rotationEffect(.degrees(angle))
        .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
        .accessibilityHidden(true)
    }
}

/// Top bar of the scrapbook screens: "‹ Back" on the left, a small caps step label on the right
/// ("01 / 03 · MEDIA").
struct ScrapTopBar<Trailing: View>: View {
    let back: String
    let label: String
    var onBack: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Button {
                if let onBack { onBack() } else { dismiss() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.subheadline.weight(.semibold))
                    Text(back)
                }
            }
            .buttonStyle(JournalSecondaryButtonStyle())
            .accessibilityLabel("Back to \(back)")
            Spacer()
            trailing()
            JournalLabel(label)
        }
    }
}

extension ScrapTopBar where Trailing == EmptyView {
    init(back: String, label: String, onBack: (() -> Void)? = nil) {
        self.init(back: back, label: label, onBack: onBack) { EmptyView() }
    }
}

/// Big serif title and the line under it ("Pick media" / "Select as many photos and videos as you like.").
struct ScrapHeading: View {
    let title: String
    let subtitle: String
    @Environment(\.journal) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(JournalFont.pageTitle)
                .foregroundStyle(palette.title)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(subtitle).foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The gold button pinned to the bottom of a step ("Continue with 6 items →").
struct ScrapBottomButton: View {
    let title: String
    var arrow = true
    var enabled = true
    let action: () -> Void
    @Environment(\.journal) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                if arrow { Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(JournalPrimaryButtonStyle())
        .disabled(!enabled)
        // Disabled: the card colours (readable in both themes), not a faded gold.
        .overlay {
            if !enabled {
                HStack(spacing: 8) {
                    Text(title)
                    if arrow { Image(systemName: "arrow.right").font(.subheadline.weight(.semibold)) }
                }
                .font(.headline)
                .foregroundStyle(palette.secondary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(palette.inner, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(palette.page.opacity(0.95))
    }
}

/// A card row: icon or picture, title, detail, and a radio, tick or chevron on the right.
struct ScrapOptionRow<Leading: View>: View {
    enum Accessory { case chevron, radio(Bool), check(Bool), none }

    let title: String
    let detail: String
    var accessory: Accessory = .chevron
    var highlighted = false
    let action: () -> Void
    @ViewBuilder var leading: () -> Leading
    @Environment(\.journal) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                leading()
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.title3.weight(.semibold)).foregroundStyle(palette.text)
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                switch accessory {
                case .chevron: Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
                case .radio(let on): Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.title3).foregroundStyle(on ? palette.accent : palette.text)
                case .check(let on): if on { Image(systemName: "checkmark").font(.headline).foregroundStyle(palette.accent) }
                case .none: EmptyView()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(highlighted ? palette.accent : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}

/// Small kraft square showing a layout's slots as grey boxes (the pictures in "Base template").
struct LayoutThumbnail: View {
    let frames: [SlotFrame]
    var side: CGFloat = 52

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScrapColors.kraft
            ForEach(Array(frames.enumerated()), id: \.offset) { _, frame in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: 0x8C9590))
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                    .frame(width: frame.width * (side - 10), height: frame.height * (side - 10))
                    .offset(x: 5 + frame.x * (side - 10), y: 5 + frame.y * (side - 10))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Small rounded tag like "Feb 14–18" or "+ Add from before/after these dates".
struct ScrapChip: View {
    let title: String
    var action: (() -> Void)?
    @Environment(\.journal) private var palette

    var body: some View {
        let label = Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.text)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 14).frame(minHeight: 40)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.inner, lineWidth: 1))
        if let action {
            Button(action: action) { label }.buttonStyle(.plain)
        } else {
            label
        }
    }
}

/// "✦ Your 6 selected items stay selected." hint card.
struct ScrapHint: View {
    let text: String
    @Environment(\.journal) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkle").font(.caption).foregroundStyle(palette.label).padding(.top, 3)
            Text(text).foregroundStyle(palette.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The journal page used by every scrapbook screen: same background as Trips, tab bar hidden on
/// the steps that fill the screen.
struct ScrapScreen<Content: View>: View {
    var hidesTabBar = true
    @ViewBuilder var content: () -> Content

    var body: some View {
        JournalPage { content() }
            .toolbar(hidesTabBar ? .hidden : .automatic, for: .tabBar)
    }
}

/// Chips side by side when they fit, else stacked (long chips were getting cut off).
struct ChipRow<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content() }
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }
}
