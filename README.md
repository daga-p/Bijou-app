# Bijou

An iOS app that recommends movies and series from your taste, your watch history,
ratings, reviews and what's trending. SwiftUI, iOS 17+. Free, with no ads.

This product uses the TMDB API but is not endorsed or certified by TMDB.
Bijou uses Trakt but is not endorsed or certified by Trakt.

## Run it

1. Install Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
2. Get a free TMDB key: themoviedb.org > Settings > API > **API Read Access Token**.
3. `cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig` and paste the token.
   Optionally add an OMDb key for IMDb / Rotten Tomatoes / Metacritic scores, and Trakt app
   Client ID (create an app at developer.trakt.tv/apps, redirect URI `urn:ietf:wg:oauth:2.0:oob`)
   for Connect Trakt. Trakt no longer issues a Client Secret, and Bijou doesn't need one.
4. `xcodegen` then open `Bijou.xcodeproj` and run on a simulator.

## What's in v1

| Feature you asked for | v1 | How |
|---|---|---|
| Short onboarding: genres, actors, movies, series | Yes | Welcome screen, then 5 steps: genres you love, "Anything you'd rather skip?" (genres, titles and people that are never suggested), "Seen any of these?" with thumbs (plus search), people search, services you pay for |
| Mark as seen, thumbs up / down | Yes | One tap on tonight's pick, on every row, in the bar on the detail screen, or long-press any poster. Thumbs up also marks the title as seen; thumbs down on a title you haven't watched only removes it, like Not for me |
| Platform tag on each title | Yes | Loaded per title from TMDB / JustWatch for your region. Pink with a tick when it is a service you pay for |
| Tonight's picks | Yes | A swipeable carousel of the top five picks, each with Later, Not for me, Seen and Loved it. After Seen or a thumb, a bar offers both thumbs and Undo |
| Trending now | Yes | Top of home: "New and acclaimed" (released in the last 75 days, rated 7+ on TMDB) and "Buzzing this week" (TMDB weekly trending) |
| Recommendations | Yes | Merges "more like this" from favourites and history, favourite actors' best work, popular titles in your genres on your services, and weekly trending. Ranked on-device (`RecommendationEngine.swift`) against a taste profile learned from the quiz, thumbs, hidden and saved titles: genres, themes (TMDB keywords), cast and directors. Ruled-out genres and people never appear; the top picks are arranged for variety and each carries a "why" label |
| Connect streaming accounts / history | Partly | Trakt sign-in, Netflix CSV import (matched to TMDB), manual "mark watched". Others: see below |
| IMDb score | Yes, with OMDb key | IMDb, Rotten Tomatoes, Metacritic via OMDb; TMDB score always |
| User reviews | Yes | TMDB user reviews on the detail screen |
| Social media virals | Proxy only | "Trending this week" from TMDB. Real social signals are a later step |
| Where to watch | Yes | TMDB / JustWatch providers per region, highlights services you have |

## Modules added after v1

| Module | What it does | Where |
|---|---|---|
| Prism | Pick a mood and how long you have, get three "gems". Shuffle for three more | Card under tonight's picks (`Prism.swift`, `PrismView.swift`) |
| Watch Together | Two people swipe the same 15 cards; Bijou shows what both want. Pass the phone, or invite with a QR code or pasted code. No server | Together tab (`Duet.swift`, `DuetView.swift`) |
| Top 100 | The 100 best-rated movies and series, overall and per genre, ranked by TMDB audience ratings. "On my services" and "Hide seen" switches, a seen counter, lists kept on the phone for a day | Top 100 tab and a shortcut on For you (`Top100.swift`, `Top100View.swift`) |
| Ask Bijou | Type what you fancy in plain words, or a title. Rules understand the request; iPhones with Apple Intelligence also use the on-device model | Ask tab (`AskBijou.swift`, `OnDeviceAsk.swift`, `AskView.swift`) |
| Not for me | Hides a title everywhere for good without marking it seen, with Undo. Restore from Library | `AppStore.hide` |
| Imports | One "Import a file" button for Netflix, Letterboxd, IMDb and TV Time CSV files; star ratings become thumbs | Library (`HistoryImport.swift`) |
| New episode alerts | Bell on every series page, "Coming up" in Library, local notifications on the air date | `EpisodeAlerts.swift` |
| Later | The "To watch" half of Library, for saved titles: where each streams, when it was saved, All/Series/Movies, "On my services", sorting, and "Pick one for me" | Library tab (`Later.swift`, `LaterView.swift`) |
| Settings | Gear on For you and Library. "Only show titles on my services" switch, services, country, redo the taste quiz | `SettingsView.swift` |

Run `xcodegen` again after pulling, so the new files, the `bijou://` link scheme and the
background refresh setting reach the Xcode project.

## Data sources: what's realistic

**Streaming history.** Netflix, Max, Prime Video, Disney+ and Apple TV+ have no public
API for watch history, and logging in on the user's behalf breaks their terms. Options:
- *Netflix CSV export* (in v1): Account > Profile > Viewing activity > Download all. Free and
  reliable, but manual and Netflix-only.
- *Trakt* (in the app): one sign-in with a short code; brings in everything the user logged on
  Trakt, including what media players and apps synced there. Since mid-2026 free Trakt accounts
  can connect only one third-party app at a time (VIP can connect more).
- *GDPR data requests* (Prime, Max, Disney+): users can request their data, but it takes days
  and every format is different. Possible later, not worth it for v1.
- *"Services you pay for"* (in v1) plus "mark watched" covers the rest with no logins.

**Ratings.** IMDb's official API is a paid enterprise licence through AWS Data Exchange.
OMDb is cheap (from about $1/month) and widely used but isn't licensed by IMDb, so check
the terms before a public launch. TMDB's own score needs no extra deal.

**Metadata, reviews, trending, where to watch.** TMDB is free for non-commercial apps and
requires attribution ("Data from TMDB", JustWatch for providers). A paid app or one with
ads needs TMDB's commercial licence (pricing on request).

**Social virals.** TikTok, Instagram and X don't offer affordable public APIs for this.
Realistic later options: YouTube Data API (trailer views growth), Reddit's API (paid
above a free tier), Google Trends, or a small backend that tracks TMDB popularity jumps.

## Code map

- `Bijou/Views/Components/Velvet.swift`: the dark "Velvet" theme, buttons and quick actions
- `Bijou/Services/TMDBClient.swift`: search, discover, recommendations, credits, trending, details
- `Bijou/Services/TraktClient.swift`: Trakt device sign-in, token refresh, watched history
- `Bijou/Services/KeychainStore.swift`: keeps the Trakt sign-in in the Keychain
- `Bijou/Services/OMDbClient.swift`: IMDb / RT / Metacritic scores
- `Bijou/Services/NetflixHistoryParser.swift`: CSV parsing and episode grouping
- `Bijou/Services/RecommendationEngine.swift`: scoring and ranking
- `Bijou/Store/AppStore.swift`: state, candidate gathering, Netflix import, on-device JSON storage
- `Bijou/Views/Components/BijouBrand.swift`: logo mark (the faceted unicorn), wordmark and brand colours
- `Bijou/Assets.xcassets`: app icon (Night, 1024 px) and accent colour
- `Bijou/Shared/Brand.xcassets`: the unicorn logo mark, shared by the app and the widget
- `Bijou/Views/`: onboarding, For you, Prism, Ask, Watch Together, detail, Library
- `BijouWidget/`: the home-screen widget "Tonight's picks" (small, medium, large and lock screen).
  The app saves its top picks and their posters in the App Group `group.io.github.daga-p.bijou`
  (`Bijou/Services/WidgetFeed.swift`, `Bijou/Shared/WidgetSnapshot.swift`); the widget only reads them.
  Its bundle ID is `io.github.daga-p.bijou.widget`.
- `BijouTests/`: parser, ranking and widget tests

## App Store release

- Bundle ID `io.github.daga-p.bijou`, version and build number live in `project.yml`. Raise
  `CURRENT_PROJECT_VERSION` by one for every upload.
- Put your Apple Team ID in `Config/Secrets.xcconfig` as `DEVELOPMENT_TEAM`, so signing survives
  every `xcodegen generate`.
- Store builds: leave `OMDB_API_KEY` empty (OMDb is not licensed by IMDb) and use the Client ID of
  the Trakt **Production** app, or leave `TRAKT_CLIENT_ID` empty to hide Trakt.
- `Bijou/PrivacyInfo.xcprivacy` is the privacy manifest: no tracking, no collected data.
- `docs/` is the support page and privacy policy, served by GitHub Pages at
  https://daga-p.github.io/Bijou-app/ (Settings > Pages > branch `main`, folder `/docs`).
- Settings > Credits carries the TMDB, JustWatch and Trakt notices their terms ask for.

## Known limits / next steps

- API keys ship inside the app. Fine for testing; before release, move calls behind a small backend.
- No accounts or sync: data lives on the device.
- Real social signals and live two-phone Watch Together (needs a server).
