import SwiftUI

/// "Start a trip?" on the Memories map, shown when you've just arrived in a new city and no trip
/// covers today. Not drawn in Figma yet: it borrows the Trips list card (dark journal card, gold
/// small caps, serif title, gold button) so Varun can redo it in Figma later.
/// The map is always dark, so the card always uses the dark journal colours (light text).
struct StartTripCard: View {
    let city: String
    let start: () -> Void
    let notNow: () -> Void

    private let palette = JournalPalette.dark

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(palette.label).frame(width: 7, height: 7)
                JournalLabel("New city", color: palette.label)
            }
            Text("Start a trip in \(city)?")
                .font(.system(size: 24, weight: .semibold, design: .serif))
                .foregroundStyle(palette.title)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your photos from here sort themselves into it.")
                .font(.subheadline)
                .foregroundStyle(palette.secondary)
            HStack(spacing: 10) {
                Button("Start trip", action: start)
                    .buttonStyle(JournalPrimaryButtonStyle())
                    .accessibilityIdentifier("startTripSuggestion")
                Button("Not now", action: notNow)
                    .buttonStyle(JournalSecondaryButtonStyle(fill: .inner))
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topTrailing) { WashiTape().scaleEffect(0.7).offset(x: -18, y: -8) }
        .environment(\.journal, palette)
    }
}
