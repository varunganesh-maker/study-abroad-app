import SwiftUI

// Placeholders for the trip pages still being built (Dec 9). Each is replaced by its real screen
// from the Figma "Trips" page: Itinerary (24-hour day), Moments, Highlights, Recap.

struct ItineraryView: View {
    let trip: Trip
    var body: some View { ComingSoonPage(title: "Itinerary", label: "Daybook") }
}

struct MomentsView: View {
    let trip: Trip
    var body: some View { ComingSoonPage(title: "Moments", label: "Field notes") }
}

struct HighlightsView: View {
    let trip: Trip
    var body: some View { ComingSoonPage(title: "Highlights", label: "Keepsakes") }
}

struct RecapView: View {
    let trip: Trip
    var body: some View { ComingSoonPage(title: "Recap", label: "Scrapbook article") }
}

private struct ComingSoonPage: View {
    let title: String
    let label: String
    @Environment(\.journal) private var palette

    var body: some View {
        JournalPage {
            VStack(alignment: .leading, spacing: 16) {
                JournalTopBar(back: "Trip", label: label)
                Text(title).font(JournalFont.pageTitle).foregroundStyle(palette.title)
                Text("This page is coming in the next build.").foregroundStyle(palette.secondary)
            }
            .padding(.horizontal, 20)
        }
    }
}
