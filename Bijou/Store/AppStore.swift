import Foundation
import Observation

/// App state: profile, watch history and the current recommendations.
/// Everything stays on the device in one JSON file for this first version.
@MainActor
@Observable
final class AppStore {
    var profile = UserProfile()
    var watched: [WatchedItem] = []
    var recommendations: [Recommendation] = []
    var trending: [Title] = []
    /// New releases with good reviews, for the top of the home screen.
    var acclaimed: [Title] = []
    /// Titles saved with "Later".
    var watchlist: [Title] = []
    /// Titles hidden with "Not for me". They never come back in any list.
    var hidden: [Title] = []
    /// What the last "Not for me" removed, so the Undo bar can put it back.
    var lastHidden: HiddenUndo?
    /// What the last "Seen" or thumb removed, so the Undo bar can put it back.
    var lastSeen: SeenUndo?
    /// Series the user follows for new-episode alerts, and their next episodes.
    var following: [Title] = []
    var upcoming: [UpcomingEpisode] = []
    /// When each Later title was saved, keyed by `AppStore.key(for:)`.
    var laterDates: [String: Date] = [:]
    /// Settings: show only titles that stream on the services the user pays for.
    var onlyMyServices = false
    /// Titles the last Prism search found through the mood's themes.
    @ObservationIgnored var prismThemed: Set<TitleID> = []
    /// The last mood and time chosen in Prism.
    var prismChoice: PrismChoice?
    /// A Duet invite that arrived through a link or QR code and is waiting to be opened.
    var pendingDuetInvite: String?
    var isLoading = false
    var lastError: String?
    /// When the home lists were last loaded, so a long-open app can reload them.
    private(set) var lastRefresh: Date?

    /// Trakt sign-in, kept in the Keychain.
    private(set) var traktToken: TraktToken?
    var traktLastSync: Date?

    let tmdb: TMDBClient?
    let omdb: OMDbClient?
    let trakt: TraktClient?
    let engine = RecommendationEngine()
    private static let traktAccount = "trakt-token"

    init(tmdb: TMDBClient? = .fromBundle(), omdb: OMDbClient? = .fromBundle(), trakt: TraktClient? = .fromBundle()) {
        self.tmdb = tmdb
        self.omdb = omdb
        self.trakt = trakt
        self.traktToken = KeychainStore.load(TraktToken.self, account: Self.traktAccount)
        load()
        loadSavedFeatures()
        loadSavedServices()
    }

    var isTraktConnected: Bool { traktToken != nil }

    var watchedIDs: Set<TitleID> { Set(watched.map(\.id)) }
    var hiddenIDs: Set<TitleID> { Set(hidden.map(\.id)) }
    /// Everything a new suggestion must not repeat: seen and hidden titles.
    var seenOrHiddenIDs: Set<TitleID> { watchedIDs.union(hiddenIDs) }
    /// Keeps animation, anime and children's titles out unless the user asked for them.
    var taste: TasteFilter { TasteFilter(profile: profile, watched: watched) }
    /// Titles the user turned down: thumbs down on something seen, or hidden picks.

    /// Everything known about the user's taste, built fresh from the quiz, thumbs,
    /// hidden titles, the Later list and the watch history.
    var tasteProfile: TasteProfile {
        typealias Evidence = TasteProfile.Evidence
        var taste = TasteProfile(profile: profile, watched: watched)
        let favourites = Set(profile.favoriteTitles.map(\.id))
        for title in profile.favoriteTitles { taste.add(title, features: features[title.id], weight: Evidence.loved) }
        for item in watched {
            switch item.rating {
            case .up?:
                if !favourites.contains(item.id) { taste.add(item.title, features: features[item.id], weight: Evidence.loved) }
            case .down?:
                taste.add(item.title, features: features[item.id], weight: Evidence.disliked)
            case nil:
                // Unrated history is weak evidence, and none at all for what the rules keep out
                // (a shared account's cartoons). Many episodes watched count double.
                guard taste.filter.allows(item.title) else { continue }
                taste.add(item.title, features: features[item.id], weight: Evidence.watched * (item.count >= 5 ? 2 : 1))
            }
        }
        for title in hidden { taste.add(title, features: features[title.id], weight: Evidence.hidden) }
        for title in watchlist { taste.add(title, features: features[title.id], weight: Evidence.saved) }
        return taste
    }

    /// The titles the taste profile learns from, most telling first.
    private var evidenceTitles: [Title] {
        let rated = watched.filter { $0.rating != nil }.map(\.title)
        let history = watched.filter { $0.rating == nil }
            .sorted { ($0.count, $0.lastWatched ?? .distantPast) > ($1.count, $1.lastWatched ?? .distantPast) }
            .prefix(20).map(\.title)
        return profile.favoriteTitles + rated + Array(hidden.prefix(30)) + Array(watchlist.prefix(20)) + history
    }

    // MARK: Themes and cast per title

    /// Themes, cast and directors per title, loaded once and kept on the device.
    private(set) var features: [TitleID: TitleFeatures] = [:]

    /// Loads what is missing for these titles, a few at a time.
    func loadFeatures(for titles: [Title]) async {
        guard let tmdb else { return }
        var wanted: [TitleID] = []
        for title in titles where features[title.id] == nil && !wanted.contains(title.id) { wanted.append(title.id) }
        guard !wanted.isEmpty else { return }
        for start in stride(from: 0, to: wanted.count, by: 12) {
            let batch = Array(wanted[start..<min(start + 12, wanted.count)])
            let found = await withTaskGroup(of: (TitleID, TitleFeatures?).self) { group in
                for id in batch {
                    group.addTask { (id, try? await tmdb.features(for: id)) }
                }
                var out: [(TitleID, TitleFeatures?)] = []
                for await result in group { out.append(result) }
                return out
            }
            for (id, loaded) in found {
                if let loaded { features[id] = loaded }
            }
        }
        saveFeatures()
    }

    private struct FeatureEntry: Codable {
        let id: TitleID
        let features: TitleFeatures
    }

    private var featuresURL: URL { URL.documentsDirectory.appending(path: "bijou-features.json") }

    private func saveFeatures() {
        // Past 1,500 titles, keep only the ones the taste profile is built from.
        if features.count > 1500 {
            let keep = Set(evidenceTitles.map(\.id))
            features = features.filter { keep.contains($0.key) }
        }
        let entries = features.map { FeatureEntry(id: $0.key, features: $0.value) }
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: featuresURL, options: .atomic) }
    }

    private func loadSavedFeatures() {
        guard let data = try? Data(contentsOf: featuresURL),
              let entries = try? JSONDecoder().decode([FeatureEntry].self, from: data) else { return }
        features = Dictionary(entries.map { ($0.id, $0.features) }, uniquingKeysWith: { a, _ in a })
    }

    /// Thumbs, hides and saves since the last reload: the picks no longer reflect them.
    private var tasteChanged = false

    // MARK: Profile & history

    func completeOnboarding() {
        profile.onboarded = true
        lastSeen = nil
        lastHidden = nil
        save()
        Task { await refresh() }
    }

    func markWatched(_ title: Title, source: WatchSource = .manual, count: Int = 1, date: Date? = .now) {
        if let i = watched.firstIndex(where: { $0.id == title.id }) {
            watched[i].count += count
            if let date, watched[i].lastWatched.map({ date > $0 }) ?? true { watched[i].lastWatched = date }
        } else {
            if source == .manual { rememberForUndo(title) }
            watched.append(WatchedItem(title: title, source: source, lastWatched: date, count: count))
        }
        recommendations.removeAll { $0.id == title.id }
        watchlist.removeAll { $0.id == title.id }
        save()
    }

    // MARK: Undo for Seen and thumbs

    struct SeenUndo {
        let title: Title
        var recommendation: (Recommendation, Int)?
        var watchlistIndex: Int?
    }

    /// Notes where a title sat just before it is marked as seen.
    private func rememberForUndo(_ title: Title) {
        var undo = SeenUndo(title: title)
        if let i = recommendations.firstIndex(where: { $0.id == title.id }) { undo.recommendation = (recommendations[i], i) }
        if let i = watchlist.firstIndex(where: { $0.id == title.id }) { undo.watchlistIndex = i }
        lastHidden = nil
        lastSeen = undo
    }

    /// Takes back the last "Seen" or thumb and puts the title where it was.
    func undoSeen() {
        guard let undo = lastSeen else { return }
        lastSeen = nil
        watched.removeAll { $0.id == undo.title.id }
        if let pair = undo.recommendation, !recommendations.contains(where: { $0.id == undo.title.id }) {
            recommendations.insert(pair.0, at: min(pair.1, recommendations.count))
        }
        if let i = undo.watchlistIndex, !watchlist.contains(where: { $0.id == undo.title.id }) {
            watchlist.insert(undo.title, at: min(i, watchlist.count))
        }
        save()
    }

    // MARK: Streaming services by country

    /// The services on offer per country, from TMDB, most popular first. Kept on the device.
    private(set) var regionServices: [String: [StreamingService]] = [:]
    @ObservationIgnored private var serviceRequests: Set<String> = []
    @ObservationIgnored private var servicesFresh: Set<String> = []

    /// The services to offer for the user's country. A short general list until TMDB answers.
    var services: [StreamingService] { regionServices[profile.region] ?? StreamingService.common }

    /// A chosen service by id, also when the current country does not list it.
    func service(for id: Int) -> StreamingService {
        if let found = services.first(where: { $0.id == id }) { return found }
        for list in regionServices.values {
            if let found = list.first(where: { $0.id == id }) { return found }
        }
        return StreamingService.common.first { $0.id == id } ?? StreamingService(id: id, name: "Service \(id)")
    }

    /// Loads the list for the user's country, once per launch. A saved list shows in the meantime.
    func loadServices() async {
        let region = profile.region
        guard let tmdb, !servicesFresh.contains(region), !serviceRequests.contains(region) else { return }
        serviceRequests.insert(region)
        defer { serviceRequests.remove(region) }
        guard let list = try? await tmdb.streamingServices(region: region), !list.isEmpty else { return }
        regionServices[region] = list
        servicesFresh.insert(region)
        if let data = try? JSONEncoder().encode(regionServices) { try? data.write(to: servicesURL, options: .atomic) }
    }

    func toggleService(_ service: StreamingService) {
        if profile.serviceIDs.contains(service.id) {
            profile.serviceIDs.remove(service.id)
            // The "only my services" switch has nothing to filter by without services.
            if profile.serviceIDs.isEmpty { onlyMyServices = false }
        } else {
            profile.serviceIDs.insert(service.id)
        }
    }

    private var servicesURL: URL { URL.documentsDirectory.appending(path: "bijou-services.json") }

    private func loadSavedServices() {
        guard let data = try? Data(contentsOf: servicesURL),
              let saved = try? JSONDecoder().decode([String: [StreamingService]].self, from: data) else { return }
        regionServices = saved
    }

    // MARK: Streaming platform tags

    /// Streaming services per title, loaded the first time a tag appears on screen.
    private(set) var providers: [TitleID: [WatchProvider]] = [:]
    /// Titles that can be rented or bought in the user's country.
    private(set) var rentable: Set<TitleID> = []
    @ObservationIgnored private var providerRequests: Set<TitleID> = []

    /// True when a title streams on one of the user's services (as far as loaded).
    func isOnMyServices(_ title: Title) -> Bool {
        (providers[title.id] ?? []).contains { profile.serviceIDs.contains($0.id) }
    }

    /// The "only my services" switch is on and the user has chosen services.
    var filtersToMyServices: Bool { onlyMyServices && !profile.serviceIDs.isEmpty }

    /// Platforms differ by country, so a new region starts the lookups again.
    func forgetProviders() {
        providers = [:]
        rentable = []
        providerRequests = []
    }

    /// Loads the platforms of many titles at once, in small batches.
    func loadProviders(for titles: [Title]) async {
        guard let tmdb else { return }
        let region = profile.region
        let missing = titles.filter { providers[$0.id] == nil && !providerRequests.contains($0.id) }
        for start in stride(from: 0, to: missing.count, by: 12) {
            let batch = Array(missing[start..<min(start + 12, missing.count)])
            batch.forEach { providerRequests.insert($0.id) }
            let found = await withTaskGroup(of: (TitleID, [WatchProvider]?, Bool).self) { group in
                for title in batch {
                    group.addTask {
                        let result = try? await tmdb.streamProviders(for: title.id, region: region)
                        return (title.id, result?.stream, result?.rentOrBuy ?? false)
                    }
                }
                var out: [(TitleID, [WatchProvider]?, Bool)] = []
                for await result in group { out.append(result) }
                return out
            }
            for (id, list, rentOrBuy) in found {
                // A failed lookup is not remembered, so the tag tries again next time.
                if let list {
                    providers[id] = list
                    if rentOrBuy { rentable.insert(id) }
                }
                providerRequests.remove(id)
            }
        }
    }

    func loadProviders(for title: Title) async {
        guard let tmdb, providers[title.id] == nil, !providerRequests.contains(title.id) else { return }
        providerRequests.insert(title.id)
        // One retry: a tag that never appears is worse than a short wait.
        var found = try? await tmdb.streamProviders(for: title.id, region: profile.region)
        if found == nil {
            try? await Task.sleep(for: .seconds(2))
            found = try? await tmdb.streamProviders(for: title.id, region: profile.region)
        }
        if let found {
            providers[title.id] = found.stream
            if found.rentOrBuy { rentable.insert(title.id) }
        }
        providerRequests.remove(title.id)
    }

    /// What the "where to watch" tag says about a title. Every title gets an answer.
    enum Availability: Equatable {
        case loading
        case streaming(name: String, mine: Bool)
        case rentOrBuy
        case notStreaming
    }

    func availability(for title: Title) -> Availability {
        guard providers[title.id] != nil else { return .loading }
        if let platform = platform(for: title) { return .streaming(name: platform.name, mine: platform.mine) }
        return rentable.contains(title.id) ? .rentOrBuy : .notStreaming
    }

    /// The platform to show on a title's tag: one the user pays for if there is one.
    func platform(for title: Title) -> (name: String, mine: Bool)? {
        guard let list = providers[title.id], !list.isEmpty else { return nil }
        if let mine = list.first(where: { profile.serviceIDs.contains($0.id) }) {
            return (Self.shortPlatformName(mine.name), true)
        }
        return (Self.shortPlatformName(list[0].name), false)
    }

    /// "Amazon Prime Video" becomes "Prime Video", "Disney Plus" becomes "Disney+",
    /// and plan or channel suffixes are dropped so the tag stays short.
    static func shortPlatformName(_ name: String) -> String {
        var short = name
        for suffix in [" Standard with Ads", " Basic with Ads", " basic with Ads", " with Ads",
                       " Amazon Channel", " Apple TV Channel", " Roku Premium Channel"] where short.hasSuffix(suffix) {
            short = String(short.dropLast(suffix.count))
        }
        return short
            .replacingOccurrences(of: "Amazon Prime Video", with: "Prime Video")
            .replacingOccurrences(of: " Plus", with: "+")
    }

    // MARK: Not for me (hide)

    struct HiddenUndo {
        let title: Title
        var recommendation: (Recommendation, Int)?
        var trendingIndex: Int?
        var acclaimedIndex: Int?
        var watchlistIndex: Int?
    }

    /// Hides a title everywhere for good, without marking it as seen.
    func hide(_ title: Title) {
        guard !hiddenIDs.contains(title.id) else { return }
        var undo = HiddenUndo(title: title)
        if let i = recommendations.firstIndex(where: { $0.id == title.id }) {
            undo.recommendation = (recommendations.remove(at: i), i)
        }
        if let i = trending.firstIndex(where: { $0.id == title.id }) { trending.remove(at: i); undo.trendingIndex = i }
        if let i = acclaimed.firstIndex(where: { $0.id == title.id }) { acclaimed.remove(at: i); undo.acclaimedIndex = i }
        if let i = watchlist.firstIndex(where: { $0.id == title.id }) { watchlist.remove(at: i); undo.watchlistIndex = i }
        hidden.insert(title, at: 0)
        lastSeen = nil
        lastHidden = undo
        tasteChanged = true
        save()
    }

    /// Brings a hidden title back. Used by the Undo bar and the Hidden list in Library.
    func unhide(_ title: Title) {
        hidden.removeAll { $0.id == title.id }
        if let undo = lastHidden, undo.title.id == title.id {
            if let pair = undo.recommendation {
                recommendations.insert(pair.0, at: min(pair.1, recommendations.count))
            }
            if let i = undo.trendingIndex { trending.insert(title, at: min(i, trending.count)) }
            if let i = undo.acclaimedIndex { acclaimed.insert(title, at: min(i, acclaimed.count)) }
            if let i = undo.watchlistIndex { watchlist.insert(title, at: min(i, watchlist.count)) }
            lastHidden = nil
        }
        save()
    }

    // MARK: Quick actions (seen, thumbs, later)

    /// A hidden title shows as thumbs down: for a pick the two mean the same.
    func rating(for id: TitleID) -> Rating? {
        if let item = watched.first(where: { $0.id == id }) { return item.rating }
        return hiddenIDs.contains(id) ? .down : nil
    }

    /// One tap. Thumbs up also marks the title as seen. Thumbs down on a title that is
    /// not in the history only removes it, like "Not for me", and does not count it as seen.
    /// Tapping the same thumb again clears it.
    func rate(_ title: Title, _ rating: Rating) {
        if let i = watched.firstIndex(where: { $0.id == title.id }) {
            watched[i].rating = watched[i].rating == rating ? nil : rating
        } else if rating == .down {
            if hiddenIDs.contains(title.id) { unhide(title) } else { hide(title) }
            return
        } else {
            hidden.removeAll { $0.id == title.id }
            if lastHidden?.title.id == title.id { lastHidden = nil }
            rememberForUndo(title)
            watched.append(WatchedItem(title: title, source: .manual, lastWatched: .now, count: 1, rating: rating))
        }
        recommendations.removeAll { $0.id == title.id }
        watchlist.removeAll { $0.id == title.id }
        tasteChanged = true
        save()
    }

    func toggleSeen(_ title: Title) {
        if watchedIDs.contains(title.id) { removeWatched(title.id) } else { markWatched(title) }
    }

    func isInWatchlist(_ title: Title) -> Bool { watchlist.contains { $0.id == title.id } }

    func toggleWatchlist(_ title: Title) {
        if let i = watchlist.firstIndex(where: { $0.id == title.id }) {
            watchlist.remove(at: i)
            laterDates[Self.key(for: title.id)] = nil
        } else {
            watchlist.insert(title, at: 0)
            laterDates[Self.key(for: title.id)] = .now
            recommendations.removeAll { $0.id == title.id }
        }
        save()
    }

    nonisolated static func key(for id: TitleID) -> String { "\(id.type.rawValue)-\(id.id)" }

    func savedDate(for title: Title) -> Date? { laterDates[Self.key(for: title.id)] }

    /// Records a title from an import. Re-importing the same source replaces its
    /// count instead of adding to it, so importing twice doesn't double plays.
    func recordImported(_ title: Title, source: WatchSource, count: Int, date: Date?, rating: Rating? = nil) {
        if let i = watched.firstIndex(where: { $0.id == title.id }) {
            watched[i].count = watched[i].source == source ? count : max(watched[i].count, count)
            if let date, watched[i].lastWatched.map({ date > $0 }) ?? true { watched[i].lastWatched = date }
            // A thumb the user gave in Bijou wins over an imported star rating.
            if watched[i].rating == nil { watched[i].rating = rating }
        } else {
            watched.append(WatchedItem(title: title, source: source, lastWatched: date, count: count, rating: rating))
        }
        recommendations.removeAll { $0.id == title.id }
    }

    func removeWatched(_ id: TitleID) {
        watched.removeAll { $0.id == id }
        if lastSeen?.title.id == id { lastSeen = nil }
        save()
    }

    func toggleFavorite(_ title: Title) {
        if let i = profile.favoriteTitles.firstIndex(where: { $0.id == title.id }) {
            profile.favoriteTitles.remove(at: i)
        } else {
            profile.favoriteTitles.append(title)
        }
        save()
    }

    func isFavorite(_ title: Title) -> Bool { profile.favoriteTitles.contains { $0.id == title.id } }

    /// Imports a Netflix viewing-activity CSV and matches each title on TMDB.
    /// Returns (matched, total).
    func importNetflix(csv: String) async -> (matched: Int, total: Int) {
        guard let tmdb else { return (0, 0) }
        let entries = Array(NetflixHistoryParser.parse(csv).prefix(400))
        var matched = 0
        // Small batches keep us well inside TMDB's rate limits.
        for batch in stride(from: 0, to: entries.count, by: 8).map({ Array(entries[$0..<min($0 + 8, entries.count)]) }) {
            let results = await withTaskGroup(of: (NetflixHistoryParser.Entry, Title?).self) { group in
                for entry in batch {
                    group.addTask {
                        let hits = (try? await tmdb.searchMulti(entry.name)) ?? []
                        let preferred: MediaType = entry.isEpisode ? .tv : .movie
                        return (entry, hits.first { $0.type == preferred } ?? hits.first)
                    }
                }
                var out: [(NetflixHistoryParser.Entry, Title?)] = []
                for await r in group { out.append(r) }
                return out
            }
            for case let (entry, title?) in results {
                recordImported(title, source: .netflixImport, count: max(entry.count, 1), date: entry.lastWatched)
                matched += 1
            }
        }
        save()
        await refresh()
        return (matched, entries.count)
    }

    // MARK: Trakt

    func connectTrakt(with token: TraktToken) {
        traktToken = token
        try? KeychainStore.save(token, account: Self.traktAccount)
    }

    func disconnectTrakt() async {
        if let token = traktToken { await trakt?.revoke(token) }
        traktToken = nil
        KeychainStore.delete(account: Self.traktAccount)
    }

    /// Imports watched movies and shows from Trakt. Returns (matched, total).
    func importTrakt() async throws -> (matched: Int, total: Int) {
        guard let trakt, let tmdb, var token = traktToken else { return (0, 0) }
        do {
            if token.needsRefresh {
                token = try await trakt.refresh(token)
                connectTrakt(with: token)
            }
            // A fixed copy, so both downloads can read it at the same time.
            let current = token
            async let movies = trakt.watched("movies", token: current)
            async let shows = trakt.watched("shows", token: current)
            let items = try await movies + shows

            // Trakt gives TMDB ids, so we fetch posters/genres straight by id.
            struct Pending { let id: TitleID; let plays: Int; let date: Date? }
            let pending: [Pending] = items.compactMap { item in
                if let tmdbID = item.movie?.ids.tmdb {
                    return Pending(id: TitleID(type: .movie, id: tmdbID), plays: item.plays ?? 1, date: item.lastWatchedAt)
                }
                if let tmdbID = item.show?.ids.tmdb {
                    return Pending(id: TitleID(type: .tv, id: tmdbID), plays: item.plays ?? 1, date: item.lastWatchedAt)
                }
                return nil
            }
            let capped = Array(pending.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.prefix(500))
            let known = Dictionary(watched.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            var matched = 0
            for start in stride(from: 0, to: capped.count, by: 8) {
                let batch = capped[start..<min(start + 8, capped.count)]
                let results = await withTaskGroup(of: (Pending, Title?).self) { group in
                    for p in batch {
                        group.addTask {
                            if let title = known[p.id] { return (p, title) }
                            return (p, try? await tmdb.title(for: p.id))
                        }
                    }
                    var out: [(Pending, Title?)] = []
                    for await r in group { out.append(r) }
                    return out
                }
                for case let (p, title?) in results {
                    recordImported(title, source: .trakt, count: max(p.plays, 1), date: p.date)
                    matched += 1
                }
            }
            traktLastSync = .now
            save()
            await refresh()
            return (matched, items.count)
        } catch TraktClient.TraktError.unauthorized {
            // The sign-in was revoked or expired for good: forget it so the user can reconnect.
            traktToken = nil
            KeychainStore.delete(account: Self.traktAccount)
            throw TraktClient.TraktError.unauthorized
        }
    }

    // MARK: Recommendations

    /// Reloads the home lists when they are more than three hours old. Called when the app comes to the front.
    func refreshIfStale() async {
        guard profile.onboarded, !isLoading else { return }
        if let last = lastRefresh {
            let age = Date.now.timeIntervalSince(last)
            // New thumbs or hides deserve fresh picks sooner than the daily news does.
            if age < (tasteChanged ? 120 : 3 * 3600) { return }
        }
        await refresh()
    }

    func refresh() async {
        guard let tmdb else { lastError = APIError.missingKey("TMDB_READ_TOKEN").errorDescription; return }
        isLoading = true
        defer { isLoading = false }
        lastError = nil

        let profile = self.profile
        // The profile learns from themes and cast, so load those for the titles it is built from.
        await loadFeatures(for: evidenceTitles)
        tasteChanged = false
        let taste = tasteProfile
        let blocked = taste.filter.excludedGenreIDs
        // Seeds: favourites first, then the most-watched and most recent history.
        // Thumbs-up titles count like favourites; thumbs-down titles never seed picks.
        let lovedSeeds = watched.filter { $0.rating == .up }.map(\.title)
        let historySeeds = watched
            // History can hold what someone else on the account watched (children's shows): don't build on it.
            .filter { $0.rating != .down && taste.allows($0.title) }
            .sorted { ($0.count, $0.lastWatched ?? .distantPast) > ($1.count, $1.lastWatched ?? .distantPast) }
            .prefix(6)
            .map(\.title)
        var uniqueSeeds: [Title] = []
        for title in profile.favoriteTitles + lovedSeeds + historySeeds where !uniqueSeeds.contains(where: { $0.id == title.id }) {
            uniqueSeeds.append(title)
        }
        let seeds = Array(uniqueSeeds.prefix(10))
        async let freshReleases = tmdb.newAndAcclaimed(excludedGenreIDs: blocked)

        let candidates: [Candidate] = await withTaskGroup(of: [Candidate].self) { group in
            for seed in seeds {
                group.addTask {
                    ((try? await tmdb.recommendations(for: seed.id)) ?? []).map { Candidate(title: $0, signal: .similarTo(seed.name)) }
                }
            }
            for person in profile.favoritePeople.prefix(6) {
                group.addTask {
                    ((try? await tmdb.credits(for: person)) ?? []).map { Candidate(title: $0, signal: .stars(person.name)) }
                }
            }
            for type in [MediaType.movie, .tv] {
                let genres = profile.likedGenreIDs(for: type).subtracting(profile.dislikedGenreIDs(for: type))
                let blocked = taste.excludedGenreIDs(for: type)
                group.addTask {
                    let titles = (try? await tmdb.discover(type, genreIDs: genres, excludedGenreIDs: blocked,
                                                           serviceIDs: profile.serviceIDs, region: profile.region)) ?? []
                    return titles.map { title in
                        let name = title.genreIDs.lazy.compactMap { genres.contains($0) ? GenreOption.named(forID: $0, type: type) : nil }.first
                        return Candidate(title: title, signal: .genre(name ?? "your genres"))
                    }
                }
            }
            // Themes the user keeps liking ("heist", "time travel"), one search each.
            for keyword in taste.topKeywords(3) {
                for type in [MediaType.movie, .tv] {
                    let blocked = taste.excludedGenreIDs(for: type)
                    group.addTask {
                        var filter = TMDBClient.DiscoverFilter()
                        filter.keywordIDs = [keyword.id]
                        filter.excludedGenreIDs = blocked
                        filter.minRating = 6.5
                        filter.region = profile.region
                        return ((try? await tmdb.discover(type, filter: filter)) ?? []).map { Candidate(title: $0, signal: .theme(keyword.name)) }
                    }
                }
            }
            if profile.favoriteGenreKeys.contains("anime") {
                for type in [MediaType.movie, .tv] {
                    group.addTask {
                        var filter = TMDBClient.DiscoverFilter()
                        filter.genreIDs = [TasteFilter.animationID]
                        filter.originalLanguage = "ja"
                        filter.minRating = 7
                        filter.region = profile.region
                        return ((try? await tmdb.discover(type, filter: filter)) ?? []).map { Candidate(title: $0, signal: .genre("Anime")) }
                    }
                }
            }
            if profile.favoriteGenreKeys.contains("reality") && !profile.dislikedGenreKeys.contains("reality") {
                group.addTask {
                    ((try? await tmdb.realityShows(region: profile.region)) ?? [])
                        .map { Candidate(title: $0, signal: .genre(GenreOption.realityName)) }
                }
            }
            group.addTask {
                ((try? await tmdb.trending()) ?? []).map { Candidate(title: $0, signal: .trending) }
            }
            var all: [Candidate] = []
            for await batch in group { all += batch }
            return all
        }

        let skip = seenOrHiddenIDs
        // Buzz the user can act on: nothing seen or hidden, nothing outside their taste,
        // and nothing audiences already rate as poor.
        let buzzing = candidates.filter { $0.signal == .trending }.map(\.title).filter { title in
            !skip.contains(title.id) && taste.allows(title) && !(title.voteCount >= 50 && title.voteAverage < 6)
        }
        // A failed request keeps the old row instead of emptying it.
        if !buzzing.isEmpty || trending.isEmpty { trending = buzzing }
        var fresh = ((try? await freshReleases) ?? []).filter { !skip.contains($0.id) && taste.allows($0) }
        if fresh.count < 8 {
            // A quiet few months: look back over the whole year rather than show an empty row.
            let older = ((try? await tmdb.newAndAcclaimed(days: 365, excludedGenreIDs: blocked)) ?? [])
                .filter { !skip.contains($0.id) && taste.allows($0) }
            let have = Set(fresh.map(\.id))
            fresh += older.filter { !have.contains($0.id) }
        }
        if !fresh.isEmpty || acclaimed.isEmpty { acclaimed = fresh }
        let exclude = skip.union(profile.favoriteTitles.map(\.id)).union(watchlist.map(\.id))
        // Themes and cast are loaded for the sixty best after a first pass; only those can become picks.
        let shortlist = engine.firstPass(candidates, taste: taste, excluding: exclude).prefix(60).map(\.title)
        await loadFeatures(for: shortlist)
        let shortlisted = Set(shortlist.map(\.id))
        recommendations = engine.rank(candidates.filter { shortlisted.contains($0.title.id) }, taste: taste,
                                      features: features, excluding: exclude)
        if candidates.isEmpty {
            lastError = "Couldn't load suggestions. Check your connection and try again."
        } else {
            lastRefresh = .now
        }
        if filtersToMyServices {
            // Settings: keep only what streams on the user's services. Checks the best 80 picks.
            let top = Array(recommendations.prefix(80))
            await loadProviders(for: top.map(\.title) + trending + acclaimed)
            recommendations = top.filter { isOnMyServices($0.title) }
            trending = trending.filter(isOnMyServices)
            acclaimed = acclaimed.filter(isOnMyServices)
            if trending.count < 10 {
                // Few of this week's hits stream on the user's services: fill the row with
                // what is most popular on those services right now.
                var extra: [Title] = []
                for type in [MediaType.movie, .tv] {
                    extra += (try? await tmdb.discover(type, genreIDs: [], excludedGenreIDs: blocked,
                                                       serviceIDs: profile.serviceIDs, region: profile.region)) ?? []
                }
                let have = Set(trending.map(\.id))
                let room = 20 - trending.count
                let fill = extra
                    .filter { !have.contains($0.id) && !skip.contains($0.id) && taste.allows($0) }
                    .sorted { $0.popularity > $1.popularity }
                    .prefix(room)
                trending.append(contentsOf: fill)
            }
        }
        await refreshUpcoming()
        await updateWidget()
    }

    // MARK: Persistence

    private struct Saved: Codable {
        var profile: UserProfile
        var watched: [WatchedItem]
        var traktLastSync: Date?
        var watchlist: [Title]?
        var hidden: [Title]?
        var following: [Title]?
        var upcoming: [UpcomingEpisode]?
        var prismChoice: PrismChoice?
        var laterDates: [String: Date]?
        var onlyMyServices: Bool?
    }

    private var fileURL: URL {
        URL.documentsDirectory.appending(path: "bijou.json")
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(Saved(profile: profile, watched: watched, traktLastSync: traktLastSync,
                                                      watchlist: watchlist, hidden: hidden, following: following,
                                                      upcoming: upcoming, prismChoice: prismChoice,
                                                      laterDates: laterDates, onlyMyServices: onlyMyServices))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            lastError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        profile = saved.profile
        watched = saved.watched
        traktLastSync = saved.traktLastSync
        watchlist = saved.watchlist ?? []
        hidden = saved.hidden ?? []
        following = saved.following ?? []
        upcoming = saved.upcoming ?? []
        prismChoice = saved.prismChoice
        laterDates = saved.laterDates ?? [:]
        onlyMyServices = saved.onlyMyServices ?? false
    }
}
