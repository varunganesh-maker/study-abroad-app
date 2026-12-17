import MapKit
import SwiftUI
import WebKit

// Things stuck on a scrapbook page on top of the photos (Dec 17 2026): a map snippet of where the
// page happened, and a song (a pasted Spotify link, played in Spotify's own embed player). Both are
// drawn in the page's paper style: white card, grid tape, handwriting.

/// One extra, drawn at its normal size × `scale`, centred where the extra says.
struct PageExtraView: View {
    let extra: PageExtra
    /// Where the page's photos were taken (the map shows these).
    let points: [CLLocationCoordinate2D]
    var place: String = ""

    static func baseSize(_ kind: PageExtra.Kind) -> CGSize {
        switch kind {
        case .map: CGSize(width: 118, height: 120)
        case .song: CGSize(width: 168, height: 62)
        case .sticker: CGSize(width: 64, height: 64)
        case .stub: CGSize(width: 176, height: 80)
        }
    }

    var body: some View {
        let size = StickerCatalog.sticker(extra.title)?.shape == .word && extra.kind == .sticker
            ? CGSize(width: 140, height: 40) : Self.baseSize(extra.kind)
        Group {
            switch extra.kind {
            case .map: MapSnippetCard(points: mapPoints, place: place)
            case .song: SongCard(extra: extra)
            case .sticker:
                if let sticker = StickerCatalog.sticker(extra.title) { StickerView(sticker: sticker) }
            case .stub: TicketStubView(extra: extra)
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(extra.scale)
        .rotationEffect(.degrees(extra.tilt))
    }

    private var mapPoints: [CLLocationCoordinate2D] {
        if !points.isEmpty { return points }
        if let lat = extra.latitude, let lon = extra.longitude { return [CLLocationCoordinate2D(latitude: lat, longitude: lon)] }
        return []
    }
}

// MARK: Map snippet

/// A little paper map with a dot for every photo on the page, taped on like a polaroid.
struct MapSnippetCard: View {
    let points: [CLLocationCoordinate2D]
    let place: String
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let pad: CGFloat = 5
            let strip: CGFloat = 20
            VStack(spacing: 0) {
                ZStack {
                    ScrapColors.kraftShade
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else if points.isEmpty {
                        Image(systemName: "map").font(.title2).foregroundStyle(ScrapColors.inkSoft)
                    }
                }
                .frame(width: w - pad * 2, height: h - pad - strip)
                .clipped()
                Text(place.isEmpty ? " " : place)
                    .font(ScrapFont.hand(15))
                    .foregroundStyle(ScrapColors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: w - pad * 2, height: strip, alignment: .leading)
            }
            .padding([.top, .horizontal], pad)
            .frame(width: w, height: h, alignment: .top)
            .background(Color(hex: 0xFBF8F1))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
            .overlay(alignment: .top) { GridTape(width: 44, height: 12, angle: -6).offset(y: -6) }
        }
        .task(id: MapSnippetRenderer.cacheKey(points)) {
            image = await MapSnippetRenderer.image(for: points, size: CGSize(width: 108, height: 95))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(place.isEmpty ? "Map" : "Map of \(place)")
    }
}

/// Draws a muted Apple map (MKMapSnapshotter: on the phone's own Maps, free) with ink dots.
@MainActor
enum MapSnippetRenderer {
    private static var cache: [String: UIImage] = [:]

    static func cacheKey(_ points: [CLLocationCoordinate2D]) -> String {
        points.map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) }.joined(separator: ";")
    }

    /// The area around the points, with some room at the edges, never closer than a few streets.
    static func region(for points: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
        guard let first = points.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for p in points {
            minLat = min(minLat, p.latitude); maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude); maxLon = max(maxLon, p.longitude)
        }
        let span = MKCoordinateSpan(latitudeDelta: min(60, max(0.02, (maxLat - minLat) * 1.6)),
                                    longitudeDelta: min(60, max(0.02, (maxLon - minLon) * 1.6)))
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                                                 longitude: (minLon + maxLon) / 2), span: span)
    }

    static func image(for points: [CLLocationCoordinate2D], size: CGSize) async -> UIImage? {
        let key = cacheKey(points) + "@\(Int(size.width))x\(Int(size.height))"
        if let cached = cache[key] { return cached }
        guard let region = region(for: points) else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.mapType = .mutedStandard
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            snapshot.image.draw(at: .zero)
            // A warm wash so the map sits on the kraft page.
            UIColor(red: 0.91, green: 0.84, blue: 0.70, alpha: 0.28).setFill()
            UIRectFillUsingBlendMode(CGRect(origin: .zero, size: size), .multiply)
            for p in points {
                let at = snapshot.point(for: p)
                let dot = CGRect(x: at.x - 4, y: at.y - 4, width: 8, height: 8)
                UIColor(red: 0.94, green: 0.79, blue: 0.53, alpha: 1).setFill()
                UIBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
                UIColor(red: 0.17, green: 0.13, blue: 0.09, alpha: 1).setFill()
                UIBezierPath(ovalIn: dot).fill()
            }
        }
        if cache.count > 60 { cache.removeAll() }
        cache[key] = image
        return image
    }
}

// MARK: Stickers

/// A die-cut sticker: a navy badge with a gold picture, a gold word label, or an ink doodle drawn
/// straight on the paper. Each has the white cut edge real stickers have.
struct StickerView: View {
    let sticker: StickerCatalog.Sticker

    var body: some View {
        Group {
            switch sticker.shape {
            case .badge:
                Image(systemName: sticker.content)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xEFC986))
                    .frame(width: 56, height: 56)
                    .background(Color(hex: 0x1C2A38), in: Circle())
                    .overlay(Circle().strokeBorder(Color(hex: 0xEFC986).opacity(0.5), lineWidth: 1).padding(4))
                    .padding(3)
                    .background(Color(hex: 0xFBF8F1), in: Circle())
            case .word:
                Text(sticker.content)
                    .font(ScrapFont.hand(sticker.content.count > 12 ? 16 : 21))
                    .foregroundStyle(ScrapColors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: 0xEFC986), in: Capsule())
                    .padding(3)
                    .background(Color(hex: 0xFBF8F1), in: Capsule())
            case .doodle:
                Image(systemName: sticker.content)
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(ScrapColors.ink.opacity(0.85))
            }
        }
        .shadow(color: .black.opacity(sticker.shape == .doodle ? 0 : 0.3), radius: 2, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sticker: \(sticker.label)")
    }
}

/// "+ Sticker": four sets, tap one to stick it on the page.
struct StickerPickerView: View {
    let onPick: (StickerCatalog.Sticker) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var set = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Set", selection: $set) {
                    ForEach(StickerCatalog.sets.indices, id: \.self) { Text(StickerCatalog.sets[$0].name).tag($0) }
                }
                .pickerStyle(.segmented)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 18) {
                        ForEach(StickerCatalog.sets[set].stickers) { sticker in
                            Button {
                                onPick(sticker)
                                dismiss()
                            } label: {
                                StickerView(sticker: sticker)
                                    .frame(width: 96, height: 76)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("sticker-\(sticker.id)")
                        }
                    }
                    .padding(.vertical, 12)
                }
                .background { KraftPaper().clipShape(RoundedRectangle(cornerRadius: 8)) }
            }
            .padding(16)
            .navigationTitle("Stickers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.white)
        .lightSheet()
    }
}

// MARK: Ticket stubs

/// A torn-off ticket: notched edges, a dashed tear line, a big title and a small detail line.
struct TicketStubView: View {
    let extra: PageExtra

    private var style: StubStyle { StubStyle(rawValue: extra.style ?? "") ?? .boarding }

    private var colors: (paper: Color, ink: Color, accent: Color) {
        switch style {
        case .boarding: (Color(hex: 0x1C2A38), Color(hex: 0xF4EBDA), Color(hex: 0xEFC986))
        case .train: (Color(hex: 0xC4A574), ScrapColors.ink, Color(hex: 0x5A3A16))
        case .event: (Color(hex: 0xEFC986), ScrapColors.ink, Color(hex: 0x1C2A38))
        case .museum: (Color(hex: 0xFBF8F1), ScrapColors.ink, Color(hex: 0x70491E))
        }
    }

    var body: some View {
        let c = colors
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(style.header)
                    .font(.system(size: 8, weight: .bold).width(.expanded))
                    .kerning(1)
                    .foregroundStyle(c.accent)
                Text(extra.title.isEmpty ? style.name : extra.title)
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .foregroundStyle(c.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                if let detail = extra.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(c.ink.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Tear line.
            Rectangle()
                .fill(.clear)
                .frame(width: 1)
                .overlay(Line().stroke(c.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                .padding(.vertical, 8)
            VStack(spacing: 4) {
                Image(systemName: style.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(c.accent)
                if let date = extra.date {
                    Text(date.formatted(.dateTime.day().month(.abbreviated)).uppercased())
                        .font(.system(size: 9, weight: .bold).width(.expanded))
                        .foregroundStyle(c.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(width: 46)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(c.paper)
        // Even-odd fill cuts the notches out.
        .clipShape(TicketShape(), style: FillStyle(eoFill: true))
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ticket: \(extra.title.isEmpty ? style.name : extra.title)\(extra.detail.map { ", \($0)" } ?? "")")
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.midX, y: rect.minY)); $0.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)) }
        }
    }
}

/// A ticket: a rectangle with half-circle notches at the tear line, top and bottom.
struct TicketShape: Shape {
    func path(in rect: CGRect) -> Path {
        let notch: CGFloat = 6
        let tearX = rect.maxX - 46.5
        var path = Path(roundedRect: rect, cornerRadius: 3)
        path.addEllipse(in: CGRect(x: tearX - notch, y: rect.minY - notch, width: notch * 2, height: notch * 2))
        path.addEllipse(in: CGRect(x: tearX - notch, y: rect.maxY - notch, width: notch * 2, height: notch * 2))
        return path
    }
}

/// "+ Ticket stub": pick a look, fill in the lines, see it as you type.
struct AddStubView: View {
    let onAdd: (PageExtra) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var style = StubStyle.boarding
    @State private var title = ""
    @State private var detail = ""
    @State private var date = Date.now
    @State private var hasDate = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TicketStubView(extra: stub)
                        .frame(width: 240, height: 100)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .listRowBackground(ScrapColors.kraft)
                }
                Section("Look") {
                    Picker("Look", selection: $style) {
                        ForEach(StubStyle.allCases, id: \.self) { Label($0.name, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                Section {
                    TextField(placeholder.title, text: $title)
                        .accessibilityIdentifier("stubTitle")
                    TextField(placeholder.detail, text: $detail)
                    Toggle("Date", isOn: $hasDate)
                    if hasDate { DatePicker("On", selection: $date, displayedComponents: .date) }
                } header: {
                    Text("On the ticket")
                }
            }
            .navigationTitle("Ticket stub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onAdd(stub)
                        dismiss()
                    }
                    .bold()
                    .accessibilityIdentifier("addStub")
                }
            }
        }
        .lightSheet()
    }

    private var placeholder: (title: String, detail: String) {
        switch style {
        case .boarding: ("Sydney → Melbourne", "QF 425 · Seat 14A")
        case .train: ("Central → Katoomba", "Blue Mountains Line")
        case .event: ("Sydney Opera House", "Row F · Seat 12")
        case .museum: ("Art Gallery of NSW", "General admission")
        }
    }

    private var stub: PageExtra {
        PageExtra(kind: .stub, x: 0.34, y: 0.6, tilt: -4,
                  title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                  style: style.rawValue,
                  detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                  date: hasDate ? date : nil).clamped
    }
}

// MARK: Song

/// A song stuck on the page: cover, name in handwriting, a small "Spotify" line and a play mark.
struct SongCard: View {
    let extra: PageExtra

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Color(hex: 0x1C2A38)
                if let url = URL(string: extra.artworkURL), !extra.artworkURL.isEmpty {
                    AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color(hex: 0x1C2A38) }
                }
                Image(systemName: "play.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color(hex: 0x1C2A38).opacity(0.8), in: Circle())
            }
            .frame(width: 50, height: 50)
            .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Text(extra.title.isEmpty ? "A song" : extra.title)
                    .font(ScrapFont.hand(17))
                    .foregroundStyle(ScrapColors.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("♫  SPOTIFY")
                    .font(ScrapFont.label)
                    .kerning(1)
                    .foregroundStyle(ScrapColors.inkSoft)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(Color(hex: 0xFBF8F1))
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        .overlay(alignment: .topTrailing) { GridTape(width: 40, height: 12, angle: 8).offset(x: 8, y: -5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Song: \(extra.title.isEmpty ? "from Spotify" : extra.title)")
        .accessibilityAddTraits(.isButton)
    }
}

/// What Spotify's public "oEmbed" page says about a link: the name and cover. No account or key.
/// Only the link you pasted is sent, to Spotify.
enum SpotifyInfo {
    struct Info: Decodable {
        var title: String?
        var thumbnail_url: String?
    }

    static func lookUp(_ link: SpotifyLink) async -> Info? {
        var parts = URLComponents(string: "https://open.spotify.com/oembed")!
        parts.queryItems = [URLQueryItem(name: "url", value: link.url.absoluteString)]
        guard let url = parts.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Info.self, from: data)
    }

    /// "spotify.link/…" share links: follow them to the open.spotify.com link they stand for.
    static func resolve(_ text: String) async -> SpotifyLink? {
        if let link = SpotifyLink(text) { return link }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https", url.host() == "spotify.link" else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let final = response.url else { return nil }
        return SpotifyLink(final.absoluteString)
    }
}

/// Paste a Spotify link, see the song, add it to the page.
struct AddSongView: View {
    let onAdd: (PageExtra) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var found: (link: SpotifyLink, info: SpotifyInfo.Info?)?
    @State private var looking = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://open.spotify.com/track/…", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("spotifyLinkField")
                    if UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings {
                        Button("Paste from clipboard") {
                            text = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string ?? ""
                        }
                    }
                } header: {
                    Text("Spotify link")
                } footer: {
                    Text("In Spotify, tap ••• on a song, album or playlist, then Share › Copy link.")
                }

                if looking {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                } else if let found {
                    Section("Song") {
                        SongCard(extra: extra(found.link, found.info))
                            .frame(height: 62)
                            .padding(.vertical, 6)
                            .listRowBackground(ScrapColors.kraft)
                    }
                } else if failed {
                    Section {
                        Text("Spotify doesn't know that link. Copy it from Spotify's Share menu and try again (you need to be online).")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Add a song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let found { onAdd(extra(found.link, found.info)) }
                        dismiss()
                    }
                    .bold()
                    .disabled(found == nil)
                    .accessibilityIdentifier("addSong")
                }
            }
            // Looks the link up as soon as you paste or stop typing (no Return needed).
            .task(id: text) {
                found = nil
                failed = false
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled else { return }
                await look()
            }
        }
        .lightSheet()
    }

    private func look() async {
        looking = true
        defer { looking = false }
        guard let link = await SpotifyInfo.resolve(text) else {
            if !Task.isCancelled { failed = true }
            return
        }
        // Spotify only knows real links: a made-up or broken id gets no name back.
        guard let info = await SpotifyInfo.lookUp(link), info.title?.isEmpty == false else {
            if !Task.isCancelled { failed = true }
            return
        }
        if !Task.isCancelled { found = (link, info) }
    }

    private func extra(_ link: SpotifyLink, _ info: SpotifyInfo.Info?) -> PageExtra {
        PageExtra(kind: .song, x: 0.62, y: 0.52, tilt: -3, link: link.url.absoluteString,
                  title: info?.title ?? "", artworkURL: info?.thumbnail_url ?? "").clamped
    }
}

/// Spotify's own embed player for a song on a page, plus "Open in Spotify".
struct SongPlayerSheet: View {
    let extra: PageExtra
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let link = SpotifyLink(extra.link) {
                    SpotifyEmbed(url: link.embedURL)
                        .frame(height: link.kind == .track ? 152 : 380)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button {
                        openURL(link.url)
                    } label: {
                        Label("Open in Spotify", systemImage: "arrow.up.right.square").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
            }
            .padding(20)
            .navigationTitle(extra.title.isEmpty ? "Song" : extra.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.white)
        .lightSheet()
    }
}

/// A web view that only shows Spotify's embed page; any other link opens outside the app.
private struct SpotifyEmbed: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            let host = action.request.url?.host() ?? ""
            let isSpotify = host == "open.spotify.com" || host.hasSuffix(".spotify.com") || host.hasSuffix(".scdn.co")
            if action.navigationType == .linkActivated || (!isSpotify && action.targetFrame?.isMainFrame == true) {
                if let url = action.request.url, url.scheme == "https" { await UIApplication.shared.open(url) }
                return .cancel
            }
            return .allow
        }
    }
}
