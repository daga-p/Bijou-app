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
    var isLoading = false
    var lastError: String?

    let tmdb: TMDBClient?
    let omdb: OMDbClient?
    private let engine = RecommendationEngine()

    init(tmdb: TMDBClient? = .fromBundle(), omdb: OMDbClient? = .fromBundle()) {
        self.tmdb = tmdb
        self.omdb = omdb
        load()
    }

    var watchedIDs: Set<TitleID> { Set(watched.map(\.id)) }

    // MARK: Profile & history

    func completeOnboarding() {
        profile.onboarded = true
        save()
        Task { await refresh() }
    }

    func markWatched(_ title: Title, source: WatchSource = .manual, count: Int = 1, date: Date? = .now) {
        if let i = watched.firstIndex(where: { $0.id == title.id }) {
            watched[i].count += count
            if let date, watched[i].lastWatched.map({ date > $0 }) ?? true { watched[i].lastWatched = date }
        } else {
            watched.append(WatchedItem(title: title, source: source, lastWatched: date, count: count))
        }
        recommendations.removeAll { $0.id == title.id }
        save()
    }

    func removeWatched(_ id: TitleID) {
        watched.removeAll { $0.id == id }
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
                markWatched(title, source: .netflixImport, count: entry.count, date: entry.lastWatched)
                matched += 1
            }
        }
        await refresh()
        return (matched, entries.count)
    }

    // MARK: Recommendations

    func refresh() async {
        guard let tmdb else { lastError = APIError.missingKey("TMDB_READ_TOKEN").errorDescription; return }
        isLoading = true
        defer { isLoading = false }
        lastError = nil

        let profile = self.profile
        // Seeds: favourites first, then the most-watched and most recent history.
        let historySeeds = watched
            .sorted { ($0.count, $0.lastWatched ?? .distantPast) > ($1.count, $1.lastWatched ?? .distantPast) }
            .prefix(6)
            .map(\.title)
        let seeds = Array((profile.favoriteTitles + historySeeds).prefix(10))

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
                let genres = profile.likedGenreIDs(for: type)
                group.addTask {
                    let titles = (try? await tmdb.discover(type, genreIDs: genres, serviceIDs: profile.serviceIDs, region: profile.region)) ?? []
                    return titles.map { title in
                        let name = title.genreIDs.lazy.compactMap { genres.contains($0) ? GenreOption.named(forID: $0, type: type) : nil }.first
                        return Candidate(title: title, signal: .genre(name ?? "your genres"))
                    }
                }
            }
            group.addTask {
                ((try? await tmdb.trending()) ?? []).map { Candidate(title: $0, signal: .trending) }
            }
            var all: [Candidate] = []
            for await batch in group { all += batch }
            return all
        }

        trending = candidates.filter { $0.signal == .trending }.map(\.title)
        let exclude = watchedIDs.union(profile.favoriteTitles.map(\.id))
        recommendations = engine.rank(candidates, profile: profile, excluding: exclude)
        if candidates.isEmpty { lastError = "Couldn't load suggestions. Check your connection and TMDB token." }
    }

    // MARK: Persistence

    private struct Saved: Codable {
        var profile: UserProfile
        var watched: [WatchedItem]
    }

    private var fileURL: URL {
        URL.documentsDirectory.appending(path: "bijou.json")
    }

    func save() {
        do {
            let data = try JSONEncoder().encode(Saved(profile: profile, watched: watched))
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
    }
}
