import CoreLocation
import SwiftData
import SwiftUI

/// "For you" (from the Figma file): picks for a city, ranked by your own ratings.
/// Search box (defaults to where you are) → "Less touristy. More you." card → "Worth the detour"
/// top pick with a picture → Food, Sights, Nightlife, Day trips, Hidden gems → your want-to-go list.
/// Places come from Apple Maps (free, no key); reasons are plain, built from your ratings.
struct ForYouView: View {
    @Environment(MemoryStore.self) private var store
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Visit> { $0.statusRaw == "saved" }) private var rated: [Visit]
    @Query(sort: \WantToGoPlace.addedAt, order: .reverse) private var wantToGo: [WantToGoPlace]

    @State private var location = LocationProvider()
    @State private var target: RecommendationSearch.Target?
    @State private var searchText = ""
    @State private var candidates: [Recommender.Candidate] = []
    @State private var isLoading = false
    @State private var message: String?
    @FocusState private var searchFocused: Bool
    @AppStorage(JournalSettings.themeKey) private var themeRaw = "dark"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    searchField
                    insightCard
                        .padding(.top, 16)
                    content
                    wantToGoSection
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .journalPage() // same navy (or light paper) page as Trips and Scrapbook
        }
        .task {
            location.refresh()
            await RecommendationSearch.fillMissingKinds(rated, context: context)
            // No location after a few seconds (off, or indoors): use your newest city instead.
            try? await Task.sleep(for: .seconds(4))
            if target == nil, location.location == nil { useNewestCity() }
        }
        .onChange(of: location.location) { _, here in
            guard let here, target == nil || target?.nearYou == true else { return }
            if let target, target.nearYou,
               PlaceDetails.meters(target.center, here.coordinate) < 2_000 { return }
            Task { await show(await RecommendationSearch.currentCity(here)) }
        }
    }

    // MARK: Top of the screen

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            JournalLabel("The Field Journal")
            Text("For you")
                .font(JournalFont.pageTitle)
                .foregroundStyle(JournalSettings.palette(themeRaw).title)
            Text("Good places. Your kind of good.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 14)
    }

    private var searchField: some View {
        VStack(spacing: 0) {
            Divider().padding(.top, 14)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search a city", text: $searchText)
                    .focused($searchFocused)
                    .onChange(of: searchFocused) { _, isFocused in
                        searchText = isFocused
                            ? SearchFieldText.focused(text: searchText, showing: target?.title)
                            : SearchFieldText.unfocused(text: searchText, showing: target?.title)
                    }
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await search() } }
                    .accessibilityIdentifier("forYouSearch")
                if target?.nearYou != true {
                    Button {
                        searchFocused = false
                        if let here = location.location {
                            Task { await show(await RecommendationSearch.currentCity(here)) }
                        } else {
                            location.refresh()
                            message = "Finding where you are… if this doesn't work, turn on Location for Study Abroad in Settings."
                        }
                    } label: {
                        Image(systemName: "location")
                    }
                    .accessibilityLabel("Where I am")
                }
            }
            .padding(.vertical, 14)
        }
    }

    private var insightCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("✦  Less touristy. More you.")
                .font(.headline)
                .foregroundStyle(.tint)
            Text(result?.insight ?? Recommender.insight(ratings: ratings))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(JournalCardStyle(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Picks

    @ViewBuilder
    private var content: some View {
        if let message {
            note(message)
        }
        if isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("Finding places in \(target?.name ?? "this city")…")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 24)
        } else if target == nil {
            if message == nil { note("Search for a city above to see places picked for you.") }
        } else if let result, !result.isEmpty {
            if let top = result.top {
                Text("Worth the detour")
                    .font(.title2.bold())
                    .padding(.top, 20)
                TopPickCard(pick: top, isSaved: isSaved(top), toggleSaved: { toggleSaved(top) })
                    .padding(.top, 12)
            }
            ForEach(result.sections) { group in
                if !group.picks.isEmpty {
                    PickSection(section: group.section, picks: group.picks, isSaved: isSaved, toggleSaved: toggleSaved)
                        .padding(.top, 28)
                }
            }
        } else if !candidates.isEmpty || target != nil {
            note("Apple Maps didn't find much around \(target?.name ?? "here"). Try a bigger city nearby.")
        }
    }

    @ViewBuilder
    private var wantToGoSection: some View {
        if !wantToGo.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Want to go · \(wantToGo.count)")
                    .font(.title3.bold())
                VStack(spacing: 0) {
                    ForEach(wantToGo) { place in
                        if place.id != wantToGo.first?.id { Divider().padding(.leading, 16) }
                        Button {
                            RecommendationSearch.openInMaps(name: place.name, coordinate: place.coordinate)
                        } label: {
                            PickRow(title: place.name,
                                    subtitle: [PlaceKind.name(place.categoryRaw), place.city]
                                        .filter { !$0.isEmpty }.joined(separator: " · "),
                                    isSaved: true,
                                    toggleSaved: { remove(place) })
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(JournalCardStyle(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.top, 28)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.top, 20)
    }

    // MARK: Data

    private var ratings: [Recommender.Rated] {
        rated.compactMap { visit in
            visit.rating.map {
                Recommender.Rated(name: visit.placeName, category: visit.categoryRaw, rating: $0,
                                  latitude: visit.latitude, longitude: visit.longitude)
            }
        }
    }

    private var result: Recommender.Result? {
        guard let target, !candidates.isEmpty else { return nil }
        return Recommender.rank(candidates: candidates, ratings: ratings, center: target.center,
                                nearYou: target.nearYou, cityName: target.name)
    }

    private func search() async {
        let text = searchText
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isLoading = true
        message = nil
        if let found = await RecommendationSearch.findCity(text) {
            await show(found)
        } else {
            isLoading = false
            message = "Couldn't find \"\(text)\". Check the spelling, or add the country (\"Byron Bay, Australia\")."
        }
    }

    private func show(_ city: RecommendationSearch.Target) async {
        target = city
        searchText = city.title
        message = nil
        isLoading = true
        candidates = await RecommendationSearch.candidates(around: city.center)
        // A newer search may have started while this one was running.
        if target == city { isLoading = false }
    }

    private func useNewestCity() {
        guard let city = store.cities.max(by: { $0.newestDate < $1.newestDate }) else { return }
        let title = [city.name, city.country].compactMap { $0 }.joined(separator: ", ")
        Task {
            await show(RecommendationSearch.Target(name: city.name, title: title, center: city.center, nearYou: false))
        }
    }

    private func isSaved(_ pick: Recommender.Pick) -> Bool {
        wantToGo.contains { $0.matches(name: pick.candidate.name, coordinate: pick.candidate.coordinate) }
    }

    private func toggleSaved(_ pick: Recommender.Pick) {
        let matches = wantToGo.filter { $0.matches(name: pick.candidate.name, coordinate: pick.candidate.coordinate) }
        if matches.isEmpty {
            context.insert(WantToGoPlace(name: pick.candidate.name, category: pick.candidate.category,
                                         coordinate: pick.candidate.coordinate, city: target?.name ?? ""))
        } else {
            for match in matches { context.delete(match) }
        }
        try? context.save()
    }

    private func remove(_ place: WantToGoPlace) {
        context.delete(place)
        try? context.save()
    }
}

// MARK: - Pieces

/// "Worth the detour": big picture, name, kind, the reason in accent colour, and the source.
private struct TopPickCard: View {
    let pick: Recommender.Pick
    let isSaved: Bool
    let toggleSaved: () -> Void
    @State private var picture: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                RecommendationSearch.openInMaps(name: pick.candidate.name, coordinate: pick.candidate.coordinate)
            } label: {
                ZStack {
                    Rectangle().fill(.journalCard)
                    if let picture {
                        Image(uiImage: picture)
                            .resizable()
                            .scaledToFill()
                            .allowsHitTesting(false)
                    } else {
                        ProgressView()
                    }
                }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(pick.candidate.name) in Maps")

            HStack(alignment: .firstTextBaseline) {
                Text(pick.candidate.name)
                    .font(.title2.bold())
                Spacer()
                SaveButton(isSaved: isSaved, action: toggleSaved)
            }
            .padding(.top, 16)
            Text(pick.kindLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            if let reason = pick.reason {
                Text(reason)
                    .font(.subheadline)
                    .foregroundStyle(.tint)
                    .padding(.top, 12)
            }
            Text("Apple Maps")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 12)
        }
        .task(id: pick.id) {
            picture = nil
            picture = await RecommendationSearch.picture(of: pick.candidate.coordinate, size: CGSize(width: 362, height: 170))
        }
    }
}

/// One section ("Food"): a card of rows, then a source line underneath.
private struct PickSection: View {
    let section: Recommender.Section
    let picks: [Recommender.Pick]
    let isSaved: (Recommender.Pick) -> Bool
    let toggleSaved: (Recommender.Pick) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title)
                .font(.title3.bold())
            VStack(spacing: 0) {
                ForEach(picks) { pick in
                    if pick.id != picks.first?.id { Divider().padding(.leading, 16) }
                    Button {
                        RecommendationSearch.openInMaps(name: pick.candidate.name, coordinate: pick.candidate.coordinate)
                    } label: {
                        PickRow(title: pick.candidate.name, subtitle: pick.kindLine, reason: pick.reason,
                                isSaved: isSaved(pick), toggleSaved: { toggleSaved(pick) })
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(JournalCardStyle(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("Apple Maps · \(sourceLine)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
    }

    private var sourceLine: String {
        switch section {
        case .food: "Cafés, bakeries & restaurants nearby"
        case .sights: "Parks, beaches, museums & more"
        case .nightlife: "Bars, breweries, wineries & theatres"
        case .dayTrips: "40–250 km out: national parks, beaches, wineries"
        case .hiddenGems: "Local, non-chain spots away from the centre"
        }
    }
}

/// "Patricia Coffee Brewers / Like AP Bakery…  ›" row from the Figma frame, plus a bookmark.
private struct PickRow: View {
    let title: String
    let subtitle: String
    var reason: String?
    let isSaved: Bool
    let toggleSaved: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let reason {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.tint)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            SaveButton(isSaved: isSaved, action: toggleSaved)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Bookmark: adds to or removes from the want-to-go list.
private struct SaveButton: View {
    let isSaved: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                .font(.body)
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isSaved ? "Remove from want to go" : "Want to go")
    }
}
