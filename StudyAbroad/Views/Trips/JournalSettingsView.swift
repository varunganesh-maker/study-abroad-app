import SwiftUI

/// Journal settings (Figma "Settings", page "Trips"): Light / Dark journal theme, the cover style new
/// trips start with, and Credits. Opened from the gear on the Trips list and the trip page.
/// (The older Settings with backup and auto-add is still the slider button on the map.)
struct JournalSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            JournalPage {
                SettingsContent(done: { dismiss() })
            }
        }
    }
}

private struct SettingsContent: View {
    let done: () -> Void
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"
    @AppStorage(JournalSettings.coverStyleKey) private var coverRaw = Trip.CoverStyle.photoAndMap.rawValue
    @Environment(\.journal) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    JournalLabel("Field journal")
                    HStack {
                        Spacer()
                        Button("Done", action: done).buttonStyle(JournalPrimaryButtonStyle())
                    }
                }
                .padding(.top, 16)
                Text("Settings").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                Text("Make the journal feel like yours.").foregroundStyle(palette.secondary)

                card {
                    JournalLabel("Appearance")
                    Text("Journal theme").font(JournalFont.sectionTitle).foregroundStyle(palette.title)
                    HStack(spacing: 8) {
                        themeButton("Light", icon: "sun.max", value: "light")
                        themeButton("Dark", icon: "moon", value: "dark")
                    }
                    Text("Changes the journal background and text.").font(.subheadline).foregroundStyle(palette.secondary)
                }

                card {
                    JournalLabel("Default cover style")
                    Text("New trip covers").font(JournalFont.sectionTitle).foregroundStyle(palette.title)
                    ForEach(Trip.CoverStyle.allCases, id: \.self) { style in
                        coverRow(style)
                    }
                }

                NavigationLink {
                    CreditsView()
                } label: {
                    HStack {
                        Text("Credits").font(.title3.weight(.semibold)).foregroundStyle(palette.text)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(palette.label)
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 64)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func themeButton(_ title: String, icon: String, value: String) -> some View {
        let isOn = themeRaw == value
        return Button {
            themeRaw = value
        } label: {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(isOn ? palette.onAccent : palette.text)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(isOn ? palette.accent : palette.inner, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func coverRow(_ style: Trip.CoverStyle) -> some View {
        let isOn = coverRaw == style.rawValue
        return Button {
            coverRaw = style.rawValue
        } label: {
            HStack {
                Text(style.label).font(.headline).foregroundStyle(palette.text)
                Spacer()
                Image(systemName: isOn ? "circle.fill" : "circle")
                    .font(.footnote)
                    .foregroundStyle(palette.label)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background(palette.inner.opacity(isOn ? 1 : 0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Credits for design resources the journal look is based on.
struct CreditsView: View {
    @Environment(\.journal) private var palette

    var body: some View {
        JournalPage {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    JournalTopBar(back: "Settings", label: "Credits")
                    Text("Credits").font(JournalFont.pageTitle).foregroundStyle(palette.title)
                    VStack(alignment: .leading, spacing: 8) {
                        JournalLabel("Scrapbook kit")
                        Text("“My Scrapbook Album” by noam aharfi")
                            .font(.headline).foregroundStyle(palette.text)
                        Text("Figma Community, shared under the Figma Community Free Resource License. The journal's washi tape and paper look are based on it.")
                            .font(.subheadline).foregroundStyle(palette.secondary)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        JournalLabel("Maps and places")
                        Text("Apple Maps").font(.headline).foregroundStyle(palette.text)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 20)
            }
        }
    }
}
