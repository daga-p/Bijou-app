# Bijou: tools used to build this app

Bijou ("Bijou: What to Watch") is a free iOS app, with no ads, that recommends movies and series.
This note lists every tool, service and framework the app is built with, so anyone (or any Claude
session) picking up the project knows what is in play.

## Language and Apple frameworks

- **Swift 5.10 and SwiftUI**: all screens and logic. Targets iPhone, iOS 17 or newer, portrait only.
- **WidgetKit**: the home-screen and lock-screen widget "Tonight's picks" (`BijouWidget/`).
- **App Groups**: the shared folder `group.io.github.daga-p.bijou` the app uses to hand its picks to the widget.
- **Foundation Models (Apple Intelligence)**: on-device model behind Ask Bijou, on iPhones that have it. Other iPhones use built-in rules.
- **UserNotifications**: new-episode alerts (local notifications, no server).
- **BackgroundTasks**: refreshes picks in the background.
- **Security (Keychain)**: stores the Trakt sign-in.
- **Core Image**: draws the QR code for Watch Together invites.
- **Core Text**: loads the Manrope font.
- **UniformTypeIdentifiers**: the "Import a file" picker for CSV files.
- **Observation**: keeps screens in step with the app's data.
- **XCTest**: unit tests in `BijouTests/` (run with Cmd+U in Xcode).

There are no third-party code libraries. No CocoaPods, no Swift packages.

## Building and project setup

- **Xcode** (16 or newer): builds, runs, tests, archives and uploads the app.
- **XcodeGen**: creates `Bijou.xcodeproj` from `project.yml`. The project file is never committed. Run `xcodegen generate` after every pull.
- **Homebrew**: installs XcodeGen (`brew install xcodegen`).
- **Terminal and git**: pulling updates onto the Mac.
- **`Config/Secrets.xcconfig`** (git-ignored, copied from `Secrets.example.xcconfig`): holds the API keys and the Apple Team ID.

Update line for the Mac:
`cd ~/Bijou-app/Bijou-app && git pull && xcodegen generate && open Bijou.xcodeproj`

## Data services

- **TMDB (The Movie Database) API**: titles, posters, search, recommendations, trending, user reviews, cast, keywords and the list of streaming services per country. Free non-commercial plan, attribution required. Ads or a paid app would need a commercial licence.
- **JustWatch** (through TMDB): where each title streams. Attribution required.
- **Trakt API** (optional): sign in with a short code to import watch history. Needs only a Client ID. Hidden when `TRAKT_CLIENT_ID` is empty.
- **OMDb API** (optional): IMDb, Rotten Tomatoes and Metacritic scores. Left empty in App Store builds because OMDb is not licensed by IMDb.
- **CSV imports**: history files exported from Netflix, Letterboxd, IMDb and TV Time. Read on the phone, nothing is uploaded.

Bijou has no server and no accounts. Everything is stored on the phone as JSON files.

## Design and brand

- **Manrope** font (SIL Open Font License) for headings, files in `Bijou/Resources/Fonts`.
- **"Velvet" theme**: the dark, cinematic look (`Bijou/Views/Components/Velvet.swift`).
- **Logo and app icon**: the faceted unicorn, drawn as SVG and exported to a 1024 px PNG. Brand colours Night `#1C0B33`, violet `#7B2FF7`, pink `#FF5CB0`.
- Design mockups and the logo were made with Claude (as Claude artifacts).

## Hosting, release and distribution

- **GitHub**: source code at `daga-p/Bijou-app`, changes go in as pull requests to `main`.
- **GitHub Pages**: the support page and privacy policy from `docs/`, at https://daga-p.github.io/Bijou-app/
- **Apple Developer Program and App Store Connect**: signing, uploads, the store listing and review. Bundle ID `io.github.daga-p.bijou`, widget `io.github.daga-p.bijou.widget`.
- **Privacy manifest** (`Bijou/PrivacyInfo.xcprivacy`): no tracking, no data collected.

## How the code gets written

- **Claude** (Claude Code in a Claude project) writes the code, tests, designs and store text. It works in the cloud and cannot compile iOS apps, so every change is built and tested in Xcode on the Mac before it is released.
