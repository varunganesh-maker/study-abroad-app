import CoreLocation
import Foundation
import Testing
@testable import StudyAbroad

/// Maps and songs stuck on scrapbook pages: Spotify links are checked, saved extras stay on the page.
struct PageExtraTests {
    @Test func acceptsSpotifyShareLinks() {
        let track = SpotifyLink("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=abc123")
        #expect(track?.kind == .track)
        #expect(track?.id == "4uLU6hMCjMI75M1A2tKUQC")
        #expect(track?.url.absoluteString == "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC")
        #expect(track?.embedURL.absoluteString == "https://open.spotify.com/embed/track/4uLU6hMCjMI75M1A2tKUQC")
        #expect(SpotifyLink("  https://open.spotify.com/intl-de/album/1DFixLWuPkv3KT3TnV35m3 \n")?.kind == .album)
        #expect(SpotifyLink("https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M")?.kind == .playlist)
    }

    @Test func rejectsAnythingElse() {
        #expect(SpotifyLink("http://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC") == nil)
        #expect(SpotifyLink("https://evil.example/track/4uLU6hMCjMI75M1A2tKUQC") == nil)
        #expect(SpotifyLink("https://open.spotify.com.evil.example/track/4uLU6hMCjMI75M1A2tKUQC") == nil)
        #expect(SpotifyLink("https://open.spotify.com/artist/4uLU6hMCjMI75M1A2tKUQC") == nil)
        #expect(SpotifyLink("https://open.spotify.com/track/../../x") == nil)
        #expect(SpotifyLink("not a link") == nil)
    }

    @Test func savedExtrasStayOnThePage() {
        var wild = PageExtra(kind: .map, x: 5, y: -2, scale: 9, tilt: 90)
        wild.latitude = -33.86
        let song = PageExtra(kind: .song, link: "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC",
                             title: "Song", artworkURL: "javascript:alert(1)")
        let badSong = PageExtra(kind: .song, link: "https://evil.example/x")

        let decoded = PageExtra.decode(PageExtra.encode([wild, song, badSong]))

        #expect(decoded.count == 2)
        #expect(decoded[0].x == 0.95 && decoded[0].y == 0.05)
        #expect(decoded[0].scale == 1.5 && decoded[0].tilt == 12)
        #expect(decoded[1].artworkURL == "")
        #expect(decoded[1].title == "Song")
    }

    @Test func stickersAndStubsAreChecked() {
        let good = PageExtra(kind: .sticker, title: "gday")
        let unknown = PageExtra(kind: .sticker, title: "nope")
        let stub = PageExtra(kind: .stub, title: String(repeating: "x", count: 99), style: "fancy",
                             detail: "Row F · Seat 12", date: Date(timeIntervalSince1970: 0))

        let decoded = PageExtra.decode(PageExtra.encode([good, unknown, stub]))

        #expect(decoded.map(\.kind) == [.sticker, .stub])
        #expect(decoded[1].title.count == 40)
        #expect(decoded[1].style == StubStyle.boarding.rawValue)
        #expect(decoded[1].detail == "Row F · Seat 12")
        #expect(decoded[1].date == Date(timeIntervalSince1970: 0))
        #expect(StickerCatalog.sets.flatMap(\.stickers).count == Set(StickerCatalog.sets.flatMap(\.stickers).map(\.id)).count)
    }

    @Test func atMostTwelvePerPage() {
        let many = (0..<20).map { _ in PageExtra(kind: .map) }
        #expect(PageExtra.decode(PageExtra.encode(many)).count == PageExtra.maxPerPage)
        #expect(PageExtra.decode("").isEmpty)
        #expect(PageExtra.decode("not json").isEmpty)
    }

    @MainActor
    @Test func mapAreaFitsEveryPhoto() {
        let points = [CLLocationCoordinate2D(latitude: -33.86, longitude: 151.21),
                      CLLocationCoordinate2D(latitude: -33.89, longitude: 151.27)]
        let region = MapSnippetRenderer.region(for: points)
        #expect(region != nil)
        if let region {
            #expect(abs(region.center.latitude - -33.875) < 0.0001)
            #expect(region.span.latitudeDelta >= 0.03 && region.span.longitudeDelta >= 0.06)
        }
        #expect(MapSnippetRenderer.region(for: []) == nil)
    }
}
