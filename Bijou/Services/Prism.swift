import Foundation

/// Prism: tell Bijou your mood and how long you have, get three "gems".

enum Mood: String, CaseIterable, Codable, Identifiable {
    case light, tense, moving, mindBending, adventure, cosy, dark, real

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: "Light and funny"
        case .tense: "Edge of my seat"
        case .moving: "Feel something"
        case .mindBending: "Mind-bending"
        case .adventure: "Big adventure"
        case .cosy: "Cosy"
        case .dark: "Dark and eerie"
        case .real: "True stories"
        }
    }

    var icon: String {
        switch self {
        case .light: "face.smiling"
        case .tense: "bolt.fill"
        case .moving: "heart.fill"
        case .mindBending: "sparkles"
        case .adventure: "map.fill"
        case .cosy: "cup.and.saucer.fill"
        case .dark: "moon.stars.fill"
        case .real: "newspaper.fill"
        }
    }

    /// TMDB genre ids that fit the mood (any of them).
    func genreIDs(for type: MediaType) -> Set<Int> {
        switch (self, type) {
        case (.light, _): [35]
        case (.tense, .movie): [53, 80]
        case (.tense, .tv): [80, 9648]
        case (.moving, .movie): [18, 10749]
        case (.moving, .tv): [18]
        case (.mindBending, .movie): [878, 9648]
        case (.mindBending, .tv): [10765, 9648]
        case (.adventure, .movie): [12, 28, 14]
        case (.adventure, .tv): [10759]
        case (.cosy, .movie): [10751, 16, 10749]
        case (.cosy, .tv): [10751, 16, 35]
        case (.dark, .movie): [27, 9648]
        case (.dark, .tv): [9648, 80]
        case (.real, .movie): [99, 36]
        case (.real, .tv): [99]
        }
    }

    /// Genres that would spoil the mood.
    func excludedGenreIDs(for type: MediaType) -> Set<Int> {
        switch self {
        case .light, .cosy: type == .movie ? [27, 53, 10752] : [80, 10768]
        case .real: []
        default: [99]
        }
    }
}

enum TimeBudget: String, CaseIterable, Codable, Identifiable {
    case halfHour, hour, twoHours, evening

    var id: String { rawValue }

    var label: String {
        switch self {
        case .halfHour: "30 min"
        case .hour: "1 hour"
        case .twoHours: "2 hours"
        case .evening: "All evening"
        }
    }

    /// What fits: an episode for short slots, a film for two hours, anything for an evening.
    var types: [MediaType] {
        switch self {
        case .halfHour, .hour: [.tv]
        case .twoHours: [.movie]
        case .evening: [.movie, .tv]
        }
    }

    func maxRuntime(for type: MediaType) -> Int? {
        switch (self, type) {
        case (.halfHour, _): 35
        case (.hour, _): 65
        case (.twoHours, .movie): 125
        default: nil
        }
    }

    func minRuntime(for type: MediaType) -> Int? {
        switch (self, type) {
        case (.hour, _): 36
        case (.twoHours, .movie), (.evening, .movie): 70
        default: nil
        }
    }
}

struct PrismChoice: Codable, Equatable {
    var mood: Mood
    var time: TimeBudget

    var summary: String { "\(mood.label) · \(time.label)" }
}

/// One of the three results.
struct Gem: Identifiable, Hashable {
    let title: Title
    let matchPercent: Int
    let reason: String

    var id: TitleID { title.id }
}

enum PrismEngine {
    /// Ranks mood candidates by taste and returns the best few that were not shown yet.
    /// Pure, so "Shuffle" is just the same call with more titles in `shown`.
    static func pick(from candidates: [Title], choice: PrismChoice, profile: UserProfile,
                     personal: [Recommendation], later: Set<TitleID>, excluding: Set<TitleID>,
                     shown: Set<TitleID> = [], count: Int = 3) -> [Gem] {
        let personalByID = Dictionary(personal.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<TitleID>()
        let ranked: [(title: Title, score: Double, reason: String)] = candidates.compactMap { title in
            guard !excluding.contains(title.id), !shown.contains(title.id), seen.insert(title.id).inserted else { return nil }
            var score = RecommendationEngine.score(title: title, signals: [], likedGenres: profile.likedGenreIDs(for: title.type))
            var reason = "Fits \"\(choice.mood.label)\""
            if let rec = personalByID[title.id] {
                score += 2 + rec.score * 0.4
                if let why = rec.reasons.first { reason = why }
            }
            if later.contains(title.id) {
                score += 2.5
                reason = "From your Later list"
            }
            return (title, score, reason)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title.popularity > $1.title.popularity }

        return ranked.prefix(count).map {
            Gem(title: $0.title, matchPercent: min(99, max(60, Int((72 + $0.score * 2.2).rounded()))), reason: $0.reason)
        }
    }
}

extension AppStore {
    /// Titles that fit a mood and a time slot, favouring the user's services.
    func prismCandidates(for choice: PrismChoice) async -> [Title] {
        guard let tmdb else { return [] }
        let profile = self.profile
        func load(services: Set<Int>) async -> [Title] {
            await withTaskGroup(of: [Title].self) { group in
                for type in choice.time.types {
                    for page in 1...2 {
                        group.addTask {
                            var filter = TMDBClient.DiscoverFilter()
                            filter.genreIDs = choice.mood.genreIDs(for: type)
                            filter.excludedGenreIDs = choice.mood.excludedGenreIDs(for: type)
                            filter.minRuntime = choice.time.minRuntime(for: type)
                            filter.maxRuntime = choice.time.maxRuntime(for: type)
                            filter.minRating = 6.5
                            filter.serviceIDs = services
                            filter.region = profile.region
                            filter.page = page
                            return (try? await tmdb.discover(type, filter: filter)) ?? []
                        }
                    }
                }
                var all: [Title] = []
                for await batch in group { all += batch }
                return all
            }
        }
        var found = await load(services: profile.serviceIDs)
        // Too few on the user's services: widen to everything rather than show nothing.
        if !profile.serviceIDs.isEmpty, !filtersToMyServices, found.filter({ !seenOrHiddenIDs.contains($0.id) }).count < 9 {
            found += await load(services: [])
        }
        // Later-list titles that fit the mood are the best candidates of all.
        let fitting = watchlist.filter { title in
            choice.time.types.contains(title.type) && !choice.mood.genreIDs(for: title.type).isDisjoint(with: title.genreIDs)
        }
        if filtersToMyServices {
            await loadProviders(for: fitting)
            return fitting.filter(isOnMyServices) + found
        }
        return fitting + found
    }

    func prismGems(from candidates: [Title], choice: PrismChoice, shown: Set<TitleID>) -> [Gem] {
        PrismEngine.pick(from: candidates, choice: choice, profile: profile, personal: recommendations,
                         later: Set(watchlist.map(\.id)), excluding: seenOrHiddenIDs, shown: shown)
    }
}
