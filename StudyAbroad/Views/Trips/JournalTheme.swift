import SwiftUI

/// The look of the Trips screens ("The Field Journal" in Varun's Figma "Trips" page, Dec 2026):
/// dark navy notebook by default, or a light paper version. Settings › Journal theme switches it.
/// Older screens keep their own look until their Figma restyle.
///
/// Contrast rule: every text colour here was checked against the background it sits on
/// (JournalThemeTests): dark pages get light text, light pages get dark text.
struct JournalPalette: Equatable {
    var isDark: Bool
    /// Page background.
    var page: Color
    /// Cards and the segmented control.
    var card: Color
    /// Buttons and fields inside a card.
    var inner: Color
    /// Gold (dark) or brown (light): primary buttons, small caps labels, selected segment.
    var accent: Color
    /// Text on an accent-coloured button.
    var onAccent: Color
    /// Big serif titles.
    var title: Color
    /// Normal text.
    var text: Color
    /// Dates, hints, captions.
    var secondary: Color
    /// Small caps labels like "ON THE ROAD" (accent on dark; brown on light).
    var label: Color

    /// The same colours as numbers, so a test can check contrast.
    var rgb: [String: (Double, Double, Double)]

    var colorScheme: ColorScheme { isDark ? .dark : .light }

    static let dark = JournalPalette(
        isDark: true,
        page: Color(hex: 0x131A22), card: Color(hex: 0x1C2A38), inner: Color(hex: 0x2A3D49),
        accent: Color(hex: 0xEFC986), onAccent: Color(hex: 0x131A22),
        title: Color(hex: 0xF4EBDA), text: Color(hex: 0xF4EBDA), secondary: Color(hex: 0xB4BEC6),
        label: Color(hex: 0xEFC986),
        rgb: ["page": rgb(0x131A22), "card": rgb(0x1C2A38), "inner": rgb(0x2A3D49), "accent": rgb(0xEFC986),
              "onAccent": rgb(0x131A22), "title": rgb(0xF4EBDA), "text": rgb(0xF4EBDA),
              "secondary": rgb(0xB4BEC6), "label": rgb(0xEFC986)]
    )

    static let light = JournalPalette(
        isDark: false,
        page: Color(hex: 0xDEDFDA), card: Color(hex: 0xE9EAE7), inner: Color(hex: 0xD3DCD9),
        accent: Color(hex: 0x70491E), onAccent: .white,
        title: Color(hex: 0x142235), text: Color(hex: 0x142235), secondary: Color(hex: 0x4A5560),
        label: Color(hex: 0x70491E),
        rgb: ["page": rgb(0xDEDFDA), "card": rgb(0xE9EAE7), "inner": rgb(0xD3DCD9), "accent": rgb(0x70491E),
              "onAccent": rgb(0xFFFFFF), "title": rgb(0x142235), "text": rgb(0x142235),
              "secondary": rgb(0x4A5560), "label": rgb(0x70491E)]
    )

    static func == (a: JournalPalette, b: JournalPalette) -> Bool { a.isDark == b.isDark }

    static func rgb(_ hex: UInt32) -> (Double, Double, Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }
}

extension Color {
    init(hex: UInt32) {
        let c = JournalPalette.rgb(hex)
        self.init(red: c.0, green: c.1, blue: c.2)
    }
}

/// Settings › Journal theme and Settings › Default cover style, saved on the phone.
enum JournalSettings {
    static let themeKey = "journalTheme"            // "dark" or "light"
    static let coverStyleKey = "defaultCoverStyle"  // Trip.CoverStyle raw value

    static func palette(_ raw: String) -> JournalPalette { raw == "light" ? .light : .dark }
}

private struct JournalPaletteKey: EnvironmentKey {
    static let defaultValue = JournalPalette.dark
}

extension EnvironmentValues {
    var journal: JournalPalette {
        get { self[JournalPaletteKey.self] }
        set { self[JournalPaletteKey.self] = newValue }
    }
}

// MARK: Type

enum JournalFont {
    /// Big page titles ("Trips", "New trip").
    static let pageTitle = Font.system(size: 46, weight: .regular, design: .serif)
    /// Card titles ("Melbourne & Great Ocean Road").
    static let cardTitle = Font.system(size: 28, weight: .semibold, design: .serif)
    static let sectionTitle = Font.system(size: 24, weight: .regular, design: .serif)
    /// Small caps labels ("THE FIELD JOURNAL", "TRIP NAME").
    static let label = Font.system(size: 12, weight: .bold).width(.expanded)
    /// The handwritten line under the list ("the good stuff is in the detours").
    static let handwriting = Font.system(size: 18, weight: .regular, design: .serif).italic()
}

// MARK: Pieces

/// Page background: the journal colour, edge to edge, with the right light/dark setting for
/// system controls (date pickers, keyboards) so they match the page.
struct JournalPage<Content: View>: View {
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
    @ViewBuilder var content: () -> Content

    var body: some View {
        let palette = JournalSettings.palette(themeRaw)
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(palette.page.ignoresSafeArea())
            .environment(\.journal, palette)
            .environment(\.colorScheme, palette.colorScheme)
            .modifier(JournalTabBar(palette: palette))
            // Status bar (clock, battery) follows the page: white on navy, dark on light paper.
            .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Before iOS 26 the tab bar is a solid strip in the page colour. From iOS 26 it's a floating glass
/// bar that shows what scrolls behind it, so the strip under it is painted in the page colour
/// (white tab labels over the beige itinerary paper broke the contrast rule).
private struct JournalTabBar: ViewModifier {
    let palette: JournalPalette

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            // Keep the page colour behind the glass bar, so its labels always sit on the theme's own
            // background (no beige paper or light rows showing through it).
            content
                .toolbarColorScheme(palette.colorScheme, for: .tabBar)
                .overlay(alignment: .bottom) {
                    palette.page.frame(height: 1)
                        .ignoresSafeArea(.container, edges: .bottom)
                        .allowsHitTesting(false)
                }
        } else {
            content
                .toolbarBackground(palette.page, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
                .toolbarColorScheme(palette.colorScheme, for: .tabBar)
        }
    }
}

extension View {
    /// The journal page look (background, palette, light/dark text, tab bar) on an older screen,
    /// keeping its own navigation bar. Theme follows Settings › Journal theme.
    func journalPage() -> some View { modifier(JournalPageLook()) }
}

private struct JournalPageLook: ViewModifier {
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    func body(content: Content) -> some View {
        let palette = JournalSettings.palette(themeRaw)
        content
            .background(palette.page.ignoresSafeArea())
            .tint(palette.accent)
            .environment(\.journal, palette)
            .environment(\.colorScheme, palette.colorScheme)
            .modifier(JournalTabBar(palette: palette))
            // A solid bar in the page colour, so the title, back button and status bar take the
            // theme's text colour (an invisible bar kept the phone's own, e.g. black on navy).
            .toolbarBackground(palette.page, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
    }
}

/// "THE FIELD JOURNAL" style label.
struct JournalLabel: View {
    @Environment(\.journal) private var palette
    let text: String
    var color: Color?

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(JournalFont.label)
            .kerning(1.2)
            .foregroundStyle(color ?? palette.label)
    }
}

/// Gold (dark theme) / brown (light theme) button, e.g. "+ New trip", "Create trip", "Done".
struct JournalPrimaryButtonStyle: ButtonStyle {
    @Environment(\.journal) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(palette.onAccent)
            .padding(.horizontal, 20)
            .frame(minHeight: 50)
            .background(palette.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Dark-card button, e.g. "‹ Trips", "Open live trip →", the gear.
struct JournalSecondaryButtonStyle: ButtonStyle {
    @Environment(\.journal) private var palette
    var fill: Fill = .card

    enum Fill { case card, inner }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(palette.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(fill == .card ? palette.card : palette.inner,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Top bar used on every journal page: back button, small caps label in the middle, optional
/// trailing button.
struct JournalTopBar<Trailing: View>: View {
    @Environment(\.dismiss) private var dismiss
    let back: String?
    let label: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        // The label sits between the buttons (not under them), shrinking or cutting off if tight.
        HStack(spacing: 8) {
            if let back {
                Button { dismiss() } label: {
                    Label(back, systemImage: "chevron.left").labelStyle(BackLabelStyle())
                }
                .buttonStyle(JournalSecondaryButtonStyle())
                .accessibilityLabel("Back to \(back)")
                .fixedSize()
            }
            JournalLabel(label)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
            trailing().fixedSize()
        }
    }

    private struct BackLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 6) {
                configuration.icon.font(.subheadline.weight(.semibold))
                configuration.title
            }
        }
    }
}

extension JournalTopBar where Trailing == EmptyView {
    init(back: String?, label: String) {
        self.init(back: back, label: label) { EmptyView() }
    }
}

/// Square gear button that opens Settings.
struct JournalGearButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape.fill").font(.title3)
        }
        .buttonStyle(JournalSecondaryButtonStyle())
        .accessibilityLabel("Settings")
    }
}

/// The strip of washi tape stuck on cover photos (from the Scrapbook Kit in Varun's Figma).
struct WashiTape: View {
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(Color(hex: 0xF1EEE6).opacity(0.92)))
            let lines = Color(hex: 0xA59E8E).opacity(0.7)
            var x = size.width / 8
            while x < size.width {
                context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                               with: .color(lines), lineWidth: 1)
                x += size.width / 8
            }
            for y in [size.height / 3, size.height * 2 / 3] {
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                               with: .color(lines), lineWidth: 1)
            }
        }
        .frame(width: 92, height: 26)
        .rotationEffect(.degrees(5))
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}

/// Small gold tag on a cover photo: "● LIVE TRIP", "UP NEXT", "COMPLETED".
struct CoverTag: View {
    let text: String
    var dot = false

    var body: some View {
        HStack(spacing: 6) {
            if dot { Circle().frame(width: 7, height: 7) }
            Text(text.uppercased()).font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color(hex: 0x131A22))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(hex: 0xEFC986), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// The journal's card colour as a fill (`.background(.journalCard, in: …)`), read from the page's
/// palette, so older screens inside a JournalPage get the same cards as Trips and Scrapbook.
struct JournalCardStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color { environment.journal.card }
}

extension ShapeStyle where Self == JournalCardStyle {
    static var journalCard: JournalCardStyle { JournalCardStyle() }
}
