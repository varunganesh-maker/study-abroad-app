import Testing
@testable import StudyAbroad

/// The Trips journal's colours obey the contrast rule in both themes.
struct JournalThemeTests {
    @Test(arguments: [JournalPalette.dark, JournalPalette.light])
    func textIsReadableOnEveryBackground(palette: JournalPalette) throws {
        let rgb = palette.rgb
        for background in ["page", "card", "inner"] {
            for text in ["title", "text", "secondary", "label"] {
                let contrast = Theme.contrast(try #require(rgb[text]), try #require(rgb[background]))
                #expect(contrast >= 4.5, "\(text) on \(background) is \(contrast) in the \(palette.isDark ? "dark" : "light") theme")
            }
        }
        #expect(Theme.contrast(try #require(rgb["onAccent"]), try #require(rgb["accent"])) >= 4.5)
    }

    @Test func darkIsTheDefault() {
        #expect(JournalSettings.palette("").isDark)
        #expect(!JournalSettings.palette("light").isDark)
    }
}
