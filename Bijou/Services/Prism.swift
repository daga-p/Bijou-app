import Foundation

/// Prism: tell Bijou your mood and how long you have, get three "gems".

enum Mood: String, CaseIterable, Codable, Identifiable {
    case light, tense, moving, mindBending, adventure, cosy, dark, real, guilty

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
        case .guilty: "Guilty pleasure"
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
        case .guilty: "sparkles.tv.fill"
        }
    }

    /// How well each TMDB genre fits the mood. Positive genres are searched for and
    /// lift a title, negative ones pull it down. The mix decides the order, so a
    /// romantic comedy beats a plain drama for "Feel something".
    func genreWeights(for type: MediaType) -> [Int: Double] {
        switch (self, type) {
        // Funny first. A comedy that is also a drama or an action film is less of a laugh.
        case (.light, .movie): [35: 2, 10749: 0.5, 18: -1, 28: -0.5, 80: -0.5]
        case (.light, .tv): [35: 2, 18: -1, 10759: -0.5]
        // Thrillers. Series have no thriller genre, so crime and mystery stand in.
        case (.tense, .movie): [53: 2, 80: 0.5, 9648: 0.5, 28: 0.5]
        case (.tense, .tv): [9648: 1.5, 80: 1.5, 18: 0.5, 10759: 0.5]
        // Romance and warmth: romantic comedies, love stories, then heartfelt drama.
        case (.moving, .movie): [10749: 2.5, 35: 1, 18: 0.5]
        case (.moving, .tv): [18: 1.5, 35: 1]
        // Puzzles and ideas rather than explosions.
        case (.mindBending, .movie): [878: 1.5, 9648: 1.5, 53: 0.5, 28: -0.75, 12: -0.5]
        case (.mindBending, .tv): [10765: 1.5, 9648: 1.5, 18: 0.5, 10759: -0.5]
        case (.adventure, .movie): [12: 2, 14: 1, 28: 0.5, 878: 0.5]
        case (.adventure, .tv): [10759: 2, 10765: 1]
        // Comfort viewing: easy comedies and gentle romance.
        case (.cosy, .movie): [35: 1.5, 10749: 1.5]
        case (.cosy, .tv): [35: 2, 18: 0.5]
        case (.dark, .movie): [27: 2, 9648: 1, 53: 1]
        case (.dark, .tv): [9648: 2, 10765: 1, 80: 0.5, 18: 0.5]
        case (.real, .movie): [99: 2, 36: 1.5, 18: 0.5]
        case (.real, .tv): [99: 2]
        // Reality series: dating shows, competitions. Only series have the genre, and the
        // mood only offers series, so the film row is a stand-in that is never searched.
        case (.guilty, .movie): [10749: 2, 35: 1.5]
        case (.guilty, .tv): [GenreOption.realityID: 2]
        }
    }

    /// TMDB genre ids to search for (any of them): the ones that define the mood.
    func genreIDs(for type: MediaType) -> Set<Int> {
        Set(genreWeights(for: type).filter { $0.value >= 1.5 }.keys)
    }

    /// Genres that would spoil the mood.
    func excludedGenreIDs(for type: MediaType) -> Set<Int> {
        switch (self, type) {
        case (.light, .movie): [27, 53, 10752, 99, 36]
        case (.light, .tv): [80, 9648, 10768, 99, 10763, 10764, 10767]
        case (.tense, .movie): [35, 10749, 10402, 99]
        case (.tense, .tv): [35, 99, 10763, 10764, 10766, 10767]
        case (.moving, .movie): [27, 53, 28, 878, 80, 10752, 99]
        case (.moving, .tv): [80, 9648, 10759, 10765, 10768, 99, 10763, 10764, 10767]
        case (.mindBending, .movie): [35, 10749, 99, 10402]
        case (.mindBending, .tv): [35, 99, 10763, 10764, 10766, 10767]
        case (.adventure, .movie): [27, 99]
        case (.adventure, .tv): [99, 10763, 10764, 10766, 10767]
        case (.cosy, .movie): [27, 53, 80, 28, 878, 10752, 9648, 99]
        case (.cosy, .tv): [80, 9648, 10759, 10765, 10768, 99, 10763, 10764, 10767]
        case (.dark, .movie): [35, 10749, 12, 99, 10402]
        case (.dark, .tv): [35, 99, 10763, 10764, 10766, 10767]
        case (.real, .movie): [14, 878, 27]
        case (.real, .tv): [10764, 10767]
        case (.guilty, .movie): [27, 53, 10752, 99]
        case (.guilty, .tv): [99, 10763]
        }
    }

    /// TMDB themes (keyword ids) that define the mood, searched alongside the genres.
    /// Ids checked on themoviedb.org in December 2026.
    var keywordIDs: Set<Int> {
        switch self {
        case .light: [193171, 8201, 7312]                       // sitcom, satire, road trip
        case .tense: [12565, 10051, 10714, 10349, 275311]       // psychological thriller, heist, serial killer, survival, plot twist
        case .moving: [389245, 9673, 156924, 319357, 383896]    // romantic comedy, love, tearjerker, heartwarming, feel good
        case .mindBending: [362567, 4379, 275311, 4565]         // mind-bending, time travel, plot twist, dystopia
        case .adventure: [207372, 6956, 10349, 9715]            // quest, treasure hunt, survival, superhero
        case .cosy: [383896, 319357, 6054, 207317, 10683]       // feel good, heartwarming, friendship, christmas, coming of age
        case .dark: [6152, 3358, 10714, 277551]                 // supernatural, haunted house, serial killer, slow burn
        case .real: [9672, 33722]                               // based on true story, true crime
        case .guilty: [215119, 275693]                          // dating show, reality tv
        }
    }

    /// Reality only exists as series, so this mood offers series whatever the time slot.
    var seriesOnly: Bool { self == .guilty }

    /// The lowest TMDB score a title may have. Reality shows rate low even when people love them.
    var minRating: Double { self == .guilty ? 5.0 : 6.5 }

    /// The fewest votes a title may have, or nil for the usual floor. Reality shows get few.
    var minVotes: Int? { self == .guilty ? 20 : nil }

    /// True when a title belongs in this mood at all.
    func fits(_ title: Title) -> Bool {
        !genreIDs(for: title.type).isDisjoint(with: title.genreIDs)
            && excludedGenreIDs(for: title.type).isDisjoint(with: title.genreIDs)
    }

    /// Mood fit of one title, from its genre mix.
    func fit(_ title: Title) -> Double {
        let weights = genreWeights(for: title.type)
        return max(-2, min(title.genreIDs.reduce(0) { $0 + (weights[$1] ?? 0) }, 4))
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

    /// Movies, series or both: the time slot decides, unless the mood only has series.
    var types: [MediaType] { mood.seriesOnly ? [.tv] : time.types }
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
                     shown: Set<TitleID> = [], count: Int = 3, taste: TasteProfile? = nil,
                     features: [TitleID: TitleFeatures] = [:], themed: Set<TitleID> = []) -> [Gem] {
        let taste = taste ?? TasteProfile(profile: profile)
        let personalByID = Dictionary(personal.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<TitleID>()
        let ranked: [(title: Title, score: Double, reason: String)] = candidates.compactMap { title in
            guard !excluding.contains(title.id), !shown.contains(title.id), taste.allows(title, features: features[title.id]),
                  choice.mood.excludedGenreIDs(for: title.type).isDisjoint(with: title.genreIDs),
                  seen.insert(title.id).inserted else { return nil }
            var score = RecommendationEngine.baseScore(title, taste: taste, features: features[title.id])
            // The mood the user just chose counts for more than their general taste.
            score += choice.mood.fit(title) * 1.5
            // Found by one of the mood's themes ("feel good", "heist"): a sure fit.
            if themed.contains(title.id) { score += 1.5 }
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
        let taste = tasteProfile
        func moodFilter(for type: MediaType, services: Set<Int>) -> TMDBClient.DiscoverFilter {
            var base = TMDBClient.DiscoverFilter()
            base.excludedGenreIDs = choice.mood.excludedGenreIDs(for: type).union(taste.excludedGenreIDs(for: type))
            // Reality episodes run long and their lengths are patchy on TMDB: no length limit there.
            if !choice.mood.seriesOnly {
                base.minRuntime = choice.time.minRuntime(for: type)
                base.maxRuntime = choice.time.maxRuntime(for: type)
            }
            base.minRating = choice.mood.minRating
            base.minVotes = choice.mood.minVotes
            base.serviceIDs = services
            base.region = profile.region
            return base
        }
        /// Titles tagged with one of the mood's themes, whatever their genre.
        func loadThemed(services: Set<Int>) async -> [Title] {
            var all: [Title] = []
            for type in choice.types {
                var query = moodFilter(for: type, services: services)
                query.keywordIDs = choice.mood.keywordIDs
                all += (try? await tmdb.discover(type, filter: query)) ?? []
            }
            return all
        }
        func load(services: Set<Int>) async -> [Title] {
            await withTaskGroup(of: [Title].self) { group in
                for type in choice.types {
                    for page in 1...3 {
                        var query = moodFilter(for: type, services: services)
                        query.genreIDs = choice.mood.genreIDs(for: type)
                        query.page = page
                        let ready = query
                        group.addTask { (try? await tmdb.discover(type, filter: ready)) ?? [] }
                    }
                }
                var all: [Title] = []
                for await batch in group { all += batch }
                return all
            }
        }
        var themed = await loadThemed(services: profile.serviceIDs)
        var found = await load(services: profile.serviceIDs)
        // Too few on the user's services: widen to everything rather than show nothing.
        if !profile.serviceIDs.isEmpty, !filtersToMyServices, found.filter({ !seenOrHiddenIDs.contains($0.id) }).count < 9 {
            found += await load(services: [])
            themed += await loadThemed(services: [])
        }
        prismThemed = Set(themed.map(\.id))
        found = themed + found
        // Later-list titles that fit the mood are the best candidates of all.
        let fitting = watchlist.filter { choice.types.contains($0.type) && choice.mood.fits($0) }
        if filtersToMyServices {
            await loadProviders(for: fitting)
            return fitting.filter(isOnMyServices) + found
        }
        return fitting + found
    }

    func prismGems(from candidates: [Title], choice: PrismChoice, shown: Set<TitleID>) -> [Gem] {
        PrismEngine.pick(from: candidates, choice: choice, profile: profile, personal: recommendations,
                         later: Set(watchlist.map(\.id)), excluding: seenOrHiddenIDs, shown: shown,
                         taste: tasteProfile, features: features, themed: prismThemed)
    }
}
