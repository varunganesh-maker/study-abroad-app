# Study Abroad app

A personal iPhone app for Varun's study-abroad semester in Australia. It turns the semester into a
map of memories: places get logged, the camera roll sorts itself onto the map by city, and later
the app recommends things to do based on what Varun actually rates highly.

Current plan (v2, Nov 27 2026): https://claude.ai/artifact/5EocFSLuSThYZfDLwF8UHL
Original product plan (v1): https://claude.ai/artifact/KFxnJczCN5xMxzU99j5KvD
API research: https://claude.ai/artifact/Lz6NibGCGPySGwpCVXrjPC

## Who you're working with

Varun has very little coding experience (some Python) and has Claude write all the code.
- Explain changes in plain language. No jargon without a one-line explanation.
- Work in small slices that Varun can run on their iPhone and check.
- When Varun needs to do something in Xcode, give click-by-click steps.

## Stack

- Native iOS, **SwiftUI + MapKit**, iPhone only, iOS 17+. Swift 5 language mode.
- Apple frameworks: **Photos (PhotoKit)** for the camera roll, **Core Location** for geocoding and
  (phase 2) visit detection with `CLVisit`.
- Planned: SwiftData + iCloud (CloudKit) for storage; one small serverless function (e.g. Cloudflare
  Workers) to hold the Google Places key for recommendations.
- No paid Apple Developer account yet: builds use free signing and expire from the phone after 7 days.
  Re-run from Xcode to reinstall.

## Project layout

The Xcode project uses a *synchronized folder* (Xcode 16+): any `.swift` file added under
`StudyAbroad/` is compiled automatically. **Don't hand-edit `project.pbxproj` to add files.**

```
StudyAbroad/
  StudyAbroadApp.swift      app entry point
  ContentView.swift         permission gate + tab bar (Memories, For you, Ratings, Trips)
  Models/                   PhotoMemory (one memory on the map: photo, video, text note or voice note),
                            MemoryEntry (SwiftData: saved memory = Photos pointer + caption, or a note),
                            CityCluster, Visit (SwiftData: detected visit + rating + recap + kind of place),
                            WantToGoPlace (SwiftData: the want-to-go list on For you),
                            Trip, TripLeg, ItineraryItem, TripHighlight (SwiftData: trips, linked by tripID),
                            Scrapbook, ScrapbookPage (SwiftData: scrapbooks; pages = layout + slots of Photos keys
                            + notes, never copies), PageLayout (5 presets + custom), PageSlot, SlotFrame
  Services/
    PhotoLibraryScanner     reads geotagged photos/videos from Photos
    UntaggedMediaPlacer     gives GPS-less videos the location of a photo taken within 2 h
    CityGrouper             groups memories into cities (see below)
    KnownCities             Australian city circles (geocoder returns suburbs there)
    MemoryStore             app state, scans on launch and each time the app opens; captions; adding/removing
    MemoryLibrary           reads/writes MemoryEntry rows (auto-add, captions, notes, "Remove from app")
    AutoAddRule             the "Add new photos automatically" setting (all / from a date / between dates / off)
    CapturePlacement        where a hand-added photo with no GPS goes (neighbour within 12 h, else current location)
    CameraRollSaver         saves in-app camera shots to the camera roll with the location stamped on
    VoiceRecorder           records voice notes into the app's own storage + on-device speech-to-text
    VoiceNoteFiles          where voice notes live (Application Support/VoiceNotes)
    Backup                  backup file (captions, notes + audio, removed, ratings, auto-add) export/restore
    PhotoLoader             loads thumbnails / full images / videos on demand
    LocationProvider        current location for the map sparkle + "You're in…" card; asks for Always
    VisitMonitor            CLVisit monitoring + backup check -> pending Visit + local notification (created at app launch)
    BackupVisitDetector     backup visit check from significant location changes; VisitDedupe stops doubles
    CitySearch              "Find a city" / Cities tab search (city, country, caption words; on-device only)
    PlaceDetails            which visits + memories belong to one place (for the place page)
    PlaceNamer              coordinate -> nearest point of interest + suburb + city + kind (category)
    PlaceKind               Apple Maps categories -> friendly names + Food/Sights/Nightlife + hidden-gem kinds
    Recommender             ranks For you picks from your ratings; plain reasons (pure, unit-tested)
    RecommendationSearch    Apple Maps search for a city's places, day trips, pictures (Look Around / map)
    ScrapbookEditor         scrapbook page logic: autofill, move/swap/replace/remove, relayout (pure, tested);
                            NoteMatcher (notes you wrote that fit a photo); ScrapbookMaker (saves)
    TripPlanner             trip dates, Current/Upcoming/Past, memories -> legs, 24-hour day grid, typed times (pure, tested)
  Views/
    Theme                   colours from the Figma mockups, the contrast rule, `.lightSheet()`
    MemoriesMapView         night-style map home screen: City/Country/World switch, search, "Saved to …",
                            "Recently added" row
    MapScope                map regions + which city to open on (pure, unit-tested)
    PlaceView               a place page: rating, visits + recaps, memories there, Open in Maps
    CityStoryView           a city's page: latest-day card + "Your days" row
    AllMemoriesView         every memory in a city, by day or by type
    MemoryViewer            full-screen story viewer (TabView page style) with custom video controls
    VisitReviewView         "You've been here" sheet: 0-10 rating slider, recap, Save / Not a visit
    CaptureView             "New moment" (＋ on the map): Note (text + voice) / Photo / Video / Upload
    CaptionEditorView       caption any memory, any length (••• or "Add a caption" in the viewer)
    DateAndPlaceEditorView  "Set date & place" (••• in the viewer): fix when/where any photo, video or note
                            happened (camcorder clips). Saved on MemoryEntry (takenAt + placeSetByHand), never in Photos
    SettingsView            auto-add setting, removed memories, backup save/restore (slider button on the map)
    ForYouView              "For you" tab: city search, taste card, Worth the detour, 5 sections, want-to-go
    RatingsView             "Your ratings" tab: visits waiting for a rating (inbox), rated places, ＋ = "I was here"
    CityListView            searchable city list + CityRow + CitySearchView (magnifier on the map)
    Trips/                  the "Field Journal" Trips screens (Figma page "Trips"; PNG exports in project files
                            designs/trips/): JournalTheme (dark/light palette, shared pieces), TripsView (tab),
                            NewTripView, TripPageView, TripCoverView (+ cover options), JournalSettingsView
    Scrapbook/              Scrapbook (Figma frames in project files designs/scrapbook/; from the Trips list or a
                            trip page): ScrapbooksView, NewScrapbookFlow (start, pick media, more dates, base
                            template, make your own, fill), ScrapbookViewer (page curl, 1/2 pages, Fill a page,
                            Page overview), PageCanvas (draws a kraft page), EditPageView (change layout, edit
                            photo: move/swap/replace/remove), AddNoteView (matched notes, write a note), ScrapbookTheme,
                            PageExtras (things stuck on a page, `ScrapbookPage.extrasJSON`: map snippet, Spotify song
                            via oEmbed + embed player, stickers (`StickerCatalog`), ticket stubs (`StubStyle`))
    CameraPicker, LocationPickerView, PermissionView, AssetThumbnail (also draws note cards)
StudyAbroadTests/           unit tests (Swift Testing), no photos needed; CI runs these
StudyAbroadUITests/         UI tests (XCTest) driving the app; need photos in the simulator
scripts/make-test-media.swift  fake geotagged photos/videos for the simulator
scripts/setup-signing.sh     saves your Apple team ID in Config/Local.xcconfig (gitignored)
Config/Signing.xcconfig      shared signing settings; includes Config/Local.xcconfig
```

Settings that would normally live in Info.plist are build settings (`INFOPLIST_KEY_*`) in
`project.pbxproj`, e.g. the photo permission message.

**Signing is local, never in the project file.** `Config/Signing.xcconfig` (committed) sets
`CODE_SIGN_STYLE = Automatic` for every target and includes `Config/Local.xcconfig` (gitignored), which
holds the developer's own `DEVELOPMENT_TEAM`. `scripts/setup-signing.sh` writes that file. Never add
`DEVELOPMENT_TEAM`, `CODE_SIGN_*`, `PROVISIONING_PROFILE*` or a team ID to `project.pbxproj` or any
committed file, and never commit `Config/Local.xcconfig`. If Xcode's Signing tab adds a team to the
project file, discard that change (`git checkout -- StudyAbroad.xcodeproj/project.pbxproj`) instead of
committing it.

## Design

Screens follow Varun's Figma mockups: https://www.figma.com/design/XiGd2aOYGruzViIPRr56sN
(10 screens; Memories map, Sydney stories, All memories, Memory viewer, You've been here and Capture a
moment are built). Use the Figma
connector to read a frame before changing a screen. Accent colour is indigo (AccentColor asset).

**Contrast rule (Varun, Nov 27, permanent):** a light background always gets dark text, and a dark
background always gets light text. Check every screen and sheet, in both the phone's light and dark mode.
- The map and the memory viewer are always dark (white text). Sheets (New moment, Settings, captions,
  Find a city) are always light: put `.lightSheet()` on the sheet's own view.
- Never use `.environment(\.colorScheme, .light)` by itself on a sheet: it flips the text colour but not
  the sheet's background, which is how "New moment" ended up black text on black. `ContrastRuleTests`
  fails the build if it appears outside `Theme.swift`.
- Text on a custom colour (Theme.night, nightCard) is `.white`, with contrast 4.5:1 or better.

## How city grouping works (phase 1)

1. Photos inside a `KnownCity` circle go to that city with no network call. Needed because Apple's
   geocoder names Australian **suburbs** ("Bondi Beach"), not "Sydney".
2. Everything else is bucketed into ~0.1° (≈11 km) grid cells; one `CLGeocoder` reverse-geocode per
   cell gives the town name. Results are cached in `UserDefaults`. Apple throttles geocoding to about
   one request per second, so first launch on a big library names places progressively.
3. Cells with the same name + country merge.

`CLGeocoder` is deprecated in iOS 26 (still works; expect a warning). Moving to
`MKReverseGeocodingRequest` is a reasonable later cleanup.

## Building and checking your work

- CI: `.github/workflows/build.yml` compiles for the simulator and runs the unit tests on every PR.
- Tests: see `docs/testing.md`. ⌘U in Xcode runs unit + UI tests (shared `StudyAbroad` scheme).
- Locally on a Mac: `xcodebuild build -project StudyAbroad.xcodeproj -target StudyAbroad -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO`
- The simulator has few geotagged photos. Drag photos onto the simulator window to add some, or test
  on the real phone.

## Product goals (v2 plan)

- Varun leaves for Australia **Jan 3, 2027**. Build for a possible public App Store launch later
  (no hard-coded personal data, real onboarding), but it's Varun's personal travel app for now.
- The #1 thing to nail: **scrapbooking memories easily**, starting with captions on photos AND
  videos (any length) and fast capture.
- **Priority order:** 1 Captions + capture, 2 Visits & ratings, 3 Recommendations, 4 Trips,
  5 Scrapbook, 6 Beli, 7 Camcorder import, 8 Sharing links (last; needs a server).
- Capture: camera roll picker first, then in-app camera, voice notes, text notes, home screen widget,
  and a setting "auto-add new photos: for a trip's dates / from now on / off". Apps can't hook into
  Apple's Camera app; auto-add is the substitute.
- Budget is **~$0/month**. Free tiers only (CloudKit in the user's own iCloud, Apple geocoding,
  Google Places free allowance behind a Cloudflare Worker; CloudKit later, with a paid account). Anything paid needs Varun's yes first.
  Varun said **no** to ~$1-3/mo for Claude-written recommendation reasons (Nov 27): show plain,
  app-built reasons ("Similar to X, which you rated 9"). The Worker holds only the Google Places key.
- Music: **Spotify**, not Apple Music. Spotify's 2026 dev-mode rules cap API apps at 5 Premium users,
  so use Spotify **embed players** from a pasted link, not the Spotify API/SDK.
- **No paid Apple Developer account for now** (Varun, Nov 27): build everything on free signing.
  No CloudKit (use a backup file exported to Files/iCloud Drive instead), no widget (needs App Groups),
  no TestFlight. Don't add capabilities free signing can't provision. Builds expire after 7 days, so
  Varun is bringing the Mac to Australia and reinstalls from Xcode weekly.
- Phone: plan for iPhone 15 (no Camera Control, no Apple Intelligence on the base model).
- Name and branding are deferred; keep the Figma style.

## Roadmap to Jan 3 (must-ship line after week 5)

Each week ends with a build Varun installs and uses.
1. **Nov 30-Dec 6:** fix "View all" (swipe through every memory) and videos not showing; save
   memories in SwiftData; captions on photos and videos.
2. **Dec 7-13:** camera roll picker, auto-add setting, in-app camera, voice + text notes, backup file export/restore.
3. **Dec 14-20:** visit inbox, place page, manual "I was here", backup visit detection
   (significant-location-change; iOS 26 `didVisit` regressions reported).
4. **Dec 21-27:** recommendations (food, sights, nightlife, day trips, hidden gems; ranked by Varun's
   ratings; want-to-go list), trips with legs and auto-sorting.
5. **Dec 28-Jan 2:** trip page + highlights, bug sweep, full council version check, fresh Xcode install before the flight.

**Must-ship line.** Stretch: scrapbook v1 (auto-draft from dates, 3-4 templates, reorder).
If a week slips, cut in this order: itinerary drag-and-drop, hidden gems. Never cut captions,
capture, visits or basic recommendations.
From Sydney (Jan-Feb 2027): full scrapbook (free layout, stickers, ticket stubs, Spotify per page or
section), AI trip recap, Beli screenshot sync, camcorder import, sharing links. Widget + CloudKit sync
once Varun buys the dev account.

Already built: memories map, city grouping, Figma-styled city/all-memories/viewer screens, CLVisit
detection with "You've been here" sheet (0-10 rating + recap in SwiftData), DEBUG "Test visit" button,
captions + capture + backup file (PR 8), place page, backup visit detection, city search (PR 11).

## Backup visit detection

With location set to Always, `VisitMonitor` also runs significant-location-change monitoring (no
background mode or capability needed, so free signing works). `BackupVisitDetector` keeps ONE point
(where the phone last sat still) in UserDefaults, overwritten each time and wiped when permission drops
below Always. Staying 20 min to 8 h then moving 400 m+ makes a `Visit` with `source = .backup`. A later
real `CLVisit` for the same time replaces a pending backup visit (never a rated or dismissed one).

## How recommendations work (week 4, Dec 2026)

- Places come from **Apple Maps search (MapKit)**: free, no API key, no server, works with free signing.
  Only a city's coordinates and words like "cafe" are sent. Google Places / Tripadvisor (ratings, photos,
  opening hours) can be added later behind the Cloudflare Worker; that needs Varun's go-ahead (Google
  requires a card on file even for the free allowance).
- `Recommender` ranks by your own ratings: per-kind average (pulled towards 6.5 when there are few),
  borrowing from the group (food/sights/nightlife) for unrated kinds; small boost for close places,
  penalty for chains. Already-visited places (150 m, or same name within 1 km) are left out.
- Reasons are app-built only: "Similar to AP Bakery, which you rated 9.2" (rating 7+ of the same kind).
- Hidden gems = non-chain, quieter kinds 2.5-25 km from the centre. Day trips = 40-250 km out.
- Visits remember their kind (`Visit.categoryRaw`); older rated visits get it looked up once on For you.
- Want-to-go list (`WantToGoPlace`) is in the backup file.

## Data model (planned)

City, Place, Visit, Rating, Memory (photo library ID pointer, never a copy), BeliRating (kept separate
so imports never overwrite Varun's own ratings).

## How memories are saved (week 1)

- Every memory shown on the map has a `MemoryEntry` row. Camera roll items are pointers (`key` =
  `localIdentifier`) plus caption + `isHidden`; text/voice notes are stored whole (voice audio in
  Application Support/VoiceNotes, never the camera roll).
- Each scan, `MemoryLibrary.autoAdd` saves new camera roll items the `AutoAddRule` allows. The default is
  "All photos", so updating the app shows the same map as before. Changing the rule never removes anything.
- "Remove from app" hides a photo/video (still in Photos, caption kept); notes are deleted.
- `MemoryEntry` has defaults for every property and no unique constraints, so CloudKit can be switched on
  later without a migration.

## Rules

- Photos never leave the phone. The app stores pointers (`localIdentifier`), not copies.
- Ask Varun before starting a new phase or anything that costs money.
- Don't touch signing settings (team, signing style, provisioning) in `project.pbxproj`. See "Signing
  is local" above: a team in the shared project file breaks the build for everyone else on each pull.
- Beli has no API: screenshot sync (Vision OCR) + "Rate in Beli" buttons. Private-API sync only if Varun explicitly says go.
  BeliRating stays separate so imports never overwrite Varun's own ratings.
- Camcorder clips have no GPS: place them by matching timestamps to phone location history.

## Engineering Council Protocol (Lead Engineer)

You are the Lead Engineer (the main session, on Opus). Teammate definitions live in `.claude/agents/`:
junior-dev, qa-engineer, bloat-engineer, security-officer, the-questioner.

**Where it runs:** in Claude Code on Varun's Mac, because building and testing an iPhone app needs
Xcode and the iOS simulator. GitHub CI (`build.yml`) is the backup check. In a cloud session with no
Xcode, say so and rely on CI; don't pretend tests ran.

**Pick the right size:**
- Small fixes and bugs: Lead Engineer + qa-engineer only (spawn qa-engineer as a subagent). No team.
- Big, non-trivial features, or when Varun says "convene the council": the full team, as below.

**Full council:**
1. Spawn the team: create an Agent Team with all five teammates from their `.claude/agents/` definitions.
2. Plan: break the task down on the shared task board. junior-dev takes the first implementation while
   security-officer and the-questioner review the approach up front.
3. Cross-examine: teammates message and challenge each other directly. bloat-engineer cuts unneeded
   code, security-officer enforces the privacy rules, qa-engineer proves behavior with real
   `xcodebuild` test runs, the-questioner asks for evidence on every claim.
4. Ship: resolve deadlocks, check every task on the board is genuinely done, shut the team down
   cleanly, and give Varun a plain-language summary.

**Rough edges:** Agent Teams is experimental. Log anything that goes wrong (and the workaround) in
`docs/council-notes.md` as it happens. If teams misbehave, the same agent files work as plain
subagents: run them one at a time from the main session instead.
