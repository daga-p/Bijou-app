import Foundation

/// What Bijou understood from a request typed in plain words.
struct AskQuery: Equatable {
    var type: MediaType? = nil
    /// Keys of `GenreOption.all`, such as "comedy" or "thriller".
    var genreKeys: [String] = []
    var maxRuntime: Int? = nil
    var minYear: Int? = nil
    var maxYear: Int? = nil
    var similarTo: String? = nil
    var person: String? = nil
    var serviceIDs: Set<Int> = []
    var onlyMyServices = false
    var acclaimed = false

    /// Nothing was recognised, so the text is probably just a title.
    var isEmpty: Bool { self == AskQuery() }

    /// A short sentence that tells the user how the request was read.
    var summary: String {
        var parts: [String] = []
        if acclaimed { parts.append("Acclaimed") }
        let genres = genreKeys.compactMap { key in GenreOption.all.first { $0.id == key }?.name.lowercased() }
        if !genres.isEmpty { parts.append(genres.joined(separator: " and ")) }
        switch type {
        case .movie: parts.append("movies")
        case .tv: parts.append("series")
        case nil: parts.append(parts.isEmpty ? "Movies and series" : "movies and series")
        }
        if let similarTo { parts.append("like \(similarTo)") }
        if let person { parts.append("with \(person)") }
        if let maxRuntime { parts.append(maxRuntime >= 60 && maxRuntime % 30 == 0
                                         ? "under \(Self.hours(maxRuntime))" : "under \(maxRuntime) minutes") }
        if let minYear, let maxYear {
            parts.append(minYear == maxYear ? "from \(minYear)" : "from \(minYear) to \(maxYear)")
        } else if let minYear {
            parts.append("since \(minYear)")
        } else if let maxYear {
            parts.append("up to \(maxYear)")
        }
        if onlyMyServices { parts.append("on your services") }
        let names = StreamingService.common.filter { serviceIDs.contains($0.id) }.map(\.name)
        if !names.isEmpty { parts.append("on " + names.joined(separator: " or ")) }
        let sentence = parts.joined(separator: " ")
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
    }

    private static func hours(_ minutes: Int) -> String {
        if minutes == 60 { return "an hour" }
        if minutes == 90 { return "an hour and a half" }
        let value = Double(minutes) / 60
        return value == value.rounded() ? "\(Int(value)) hours" : "\(String(format: "%.1f", value)) hours"
    }
}

/// Turns plain words into an `AskQuery` with simple rules. Works on every iPhone and offline.
enum AskParser {

    private static let genreWords: [(key: String, words: [String])] = [
        ("comedy", ["comedy", "comedies", "funny", "hilarious", "laugh", "sitcom", "feel-good", "feel good", "uplifting", "lighthearted", "light-hearted", "romcom", "rom-com"]),
        ("thriller", ["thriller", "thrillers", "suspense", "suspenseful", "tense", "gripping"]),
        ("horror", ["horror", "scary", "creepy", "spooky", "terrifying"]),
        ("romance", ["romance", "romantic", "love story", "romcom", "rom-com"]),
        ("scifi", ["sci-fi", "scifi", "science fiction", "space", "futuristic", "dystopian", "time travel"]),
        ("crime", ["crime", "detective", "heist", "gangster", "mafia", "murder", "cop", "police"]),
        ("mystery", ["mystery", "mysteries", "whodunit", "whodunnit"]),
        ("documentary", ["documentary", "documentaries", "docuseries", "true story", "true crime"]),
        ("animation", ["animated", "animation", "cartoon", "anime", "pixar"]),
        ("family", ["family", "kids", "children"]),
        ("fantasy", ["fantasy", "magic", "magical", "dragons", "wizards"]),
        ("action", ["action", "explosions", "fight", "martial arts"]),
        ("adventure", ["adventure", "adventures", "quest"]),
        ("drama", ["drama", "dramas", "emotional", "moving", "tearjerker", "sad"]),
        ("war", ["war", "military", "political", "politics"]),
        ("western", ["western", "westerns", "cowboy", "cowboys"]),
        ("history", ["history", "historical", "period drama", "period piece"]),
        ("reality", ["reality", "dating show", "dating shows"]),
    ]

    private static let serviceWords: [(id: Int, words: [String])] = [
        (8, ["netflix"]), (1899, ["hbo", "max"]), (9, ["prime", "amazon"]), (337, ["disney"]),
        (350, ["apple tv"]), (15, ["hulu"]), (531, ["paramount"]), (1773, ["skyshowtime"]),
    ]

    private static let numberWords = ["one": 1.0, "an": 1.0, "a": 1.0, "two": 2.0, "three": 3.0, "half": 0.5]

    static func parse(_ text: String, currentYear: Int = Calendar.current.component(.year, from: .now)) -> AskQuery {
        var query = AskQuery()
        // Lowercase, with punctuation turned into spaces and a space at each end, so " word " matches whole words.
        // Full stops go too, unless they sit inside a number such as 1.5.
        let dotless = text.lowercased().replacingOccurrences(of: #"(?<!\d)\.|\.(?!\d)"#, with: " ", options: .regularExpression)
        let cleaned = dotless.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "'" || $0 == "." ? $0 : " " }
        let lower = " " + String(cleaned).split(separator: " ").joined(separator: " ") + " "
        func has(_ phrase: String) -> Bool { lower.contains(" \(phrase) ") }
        func hasAny(_ phrases: [String]) -> Bool { phrases.contains(where: has) }

        // Movie or series.
        let wantsMovie = hasAny(["movie", "movies", "film", "films", "flick"])
        let wantsSeries = hasAny(["series", "show", "shows", "tv", "sitcom", "miniseries", "docuseries", "episodes", "episode", "binge"])
        if wantsMovie != wantsSeries { query.type = wantsMovie ? .movie : .tv }

        // "like Severance", "similar to The Bear".
        if let match = firstMatch(#"\b(?:something like|similar to|in the style of|reminds me of|more like|like)\s+(.+?)(?=\s+(?:but|with|on|under|from|that|which|only)\b|[,.!?]|$)"#, in: text),
           let phrase = match.first, !phrase.isEmpty {
            let candidate = phrase.trimmingCharacters(in: .whitespaces)
            // "like a thriller" or "I'd like something funny" is not a title.
            let start = candidate.lowercased()
            let notATitle = ["a ", "an ", "to ", "something", "watching", "anything", "some "].contains { start.hasPrefix($0) }
            if !notATitle { query.similarTo = candidate }
        }

        // "with Florence Pugh", "starring Pedro Pascal", "by Greta Gerwig". Needs a capitalised full name.
        if let match = firstMatch(#"(?:with|starring|directed by|by|from director)\s+([A-Z][\p{L}'.-]+(?:\s+[A-Z][\p{L}'.-]+){1,2})"#,
                                  in: text, caseInsensitive: false),
           let name = match.first {
            query.person = name
        }

        // Genres. Words inside the "like ..." title are not genres.
        let titleWords = " " + (query.similarTo ?? "").lowercased() + " "
        for (key, words) in genreWords where words.contains(where: { has($0) && !titleWords.contains(" \($0) ") }) {
            query.genreKeys.append(key)
        }

        // Length.
        if let match = firstMatch(#"(?:under|less than|shorter than|max|at most|no longer than|within)\s+(\d+(?:\.\d+)?|one|two|three|an|a|half)\s*(?:and a half\s*)?(hours?|hrs?|h|minutes?|mins?|m)\b"#, in: lower),
           match.count == 2, let amount = Double(match[0]) ?? numberWords[match[0]] {
            let unitIsHours = match[1].hasPrefix("h")
            var minutes = unitIsHours ? amount * 60 : amount
            if unitIsHours, lower.contains("and a half") { minutes += 30 }
            query.maxRuntime = Int(minutes)
        } else if has("short") || has("quick") {
            query.maxRuntime = query.type == .tv ? 35 : 100
        }

        // Years.
        if let match = firstMatch(#"\b((?:19|20)?\d0)'?s\b"#, in: lower), let raw = match.first, let value = Int(raw) {
            let decade = value < 100 ? (value >= 30 ? 1900 + value : 2000 + value) : value
            query.minYear = decade
            query.maxYear = decade + 9
        } else if let match = firstMatch(#"(?:since|after|from)\s+((?:19|20)\d{2})\b"#, in: lower), let year = match.first.flatMap({ Int($0) }) {
            if has("from \(year)") { query.minYear = year; query.maxYear = year } else { query.minYear = year }
        } else if let match = firstMatch(#"before\s+((?:19|20)\d{2})\b"#, in: lower), let year = match.first.flatMap({ Int($0) }) {
            query.maxYear = year - 1
        } else if hasAny(["new", "recent", "latest", "this year", "just out", "brand new"]) {
            query.minYear = currentYear - 1
        } else if hasAny(["classic", "classics", "old", "oldie", "vintage"]) {
            query.maxYear = 1995
        }

        // Services.
        if hasAny(["my services", "my subscriptions", "i can stream", "i can watch now", "streaming now", "available to me"]) {
            query.onlyMyServices = true
        }
        for (id, words) in serviceWords where words.contains(where: { has("on \($0)") || has("on \($0)+") }) {
            query.serviceIDs.insert(id)
        }

        // Quality.
        if hasAny(["best", "top rated", "top-rated", "acclaimed", "award-winning", "award winning", "oscar",
                   "masterpiece", "highly rated", "must-see", "must see", "greatest"]) {
            query.acclaimed = true
        }
        return query
    }

    /// The capture groups of the first match, or nil when the pattern does not match.
    static func firstMatch(_ pattern: String, in text: String, caseInsensitive: Bool = true) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

struct AskAnswer {
    var query: AskQuery
    /// Up to three picks at a time.
    var picks: [Recommendation]
    /// Further picks behind "Three more".
    var more: [Recommendation]
    /// Titles whose name matches the text, for when the user typed a title.
    var titleMatches: [Title]
    var usedOnDeviceModel = false
}

extension AppStore {

    /// Answers a request typed in plain words.
    func ask(_ text: String) async -> AskAnswer {
        var query = AskParser.parse(text)
        var usedModel = false
        if let smarter = await OnDeviceAsk.understand(text, rules: query) {
            query = smarter
            usedModel = true
        }
        let words = text.split(separator: " ").count
        var titleMatches: [Title] = []
        if query.isEmpty || words <= 4, let tmdb {
            titleMatches = Array(((try? await tmdb.searchMulti(text)) ?? []).prefix(query.isEmpty ? 8 : 3))
        }
        var result = await self.answer(for: query)
        result.titleMatches = titleMatches.filter { !hiddenIDs.contains($0.id) }
        result.usedOnDeviceModel = usedModel
        return result
    }

    /// Finds picks for a query. Follow-up chips change the query and call this again.
    func answer(for query: AskQuery) async -> AskAnswer {
        guard let tmdb, !query.isEmpty else { return AskAnswer(query: query, picks: [], more: [], titleMatches: []) }
        let profile = self.profile
        let types: [MediaType] = query.type.map { [$0] } ?? [.movie, .tv]
        // The Settings switch makes every answer "on my services", unless a service was named.
        let mineOnly = query.onlyMyServices || (filtersToMyServices && query.serviceIDs.isEmpty)
        let services = mineOnly ? query.serviceIDs.union(profile.serviceIDs) : query.serviceIDs
        var reason = "Fits what you asked for"
        var candidates: [Title] = []
        var checkProviders = false

        if let name = query.similarTo,
           let seed = ((try? await tmdb.searchMulti(name)) ?? []).first {
            candidates = (try? await tmdb.recommendations(for: seed.id)) ?? []
            reason = "Because it is like \(seed.name)"
            checkProviders = !services.isEmpty
        } else if let name = query.person,
                  let person = ((try? await tmdb.searchPeople(name)) ?? []).first {
            candidates = (try? await tmdb.credits(for: person, limit: 40)) ?? []
            reason = "With \(person.name)"
            checkProviders = !services.isEmpty
        }

        // Animation and children's titles stay out unless the request asks for them
        // by genre, by a title to match or by a person.
        let named = query.similarTo != nil || query.person != nil
            || query.genreKeys.contains("animation") || query.genreKeys.contains("family")
        let askTaste: TasteFilter = named ? .open : taste

        if candidates.isEmpty {
            candidates = await withTaskGroup(of: [Title].self) { group in
                for type in types {
                    for page in 1...2 {
                        group.addTask {
                            var filter = TMDBClient.DiscoverFilter()
                            filter.genreIDs = Set(GenreOption.all.filter { query.genreKeys.contains($0.id) }
                                .compactMap { type == .movie ? $0.movieID : $0.tvID })
                            filter.excludedGenreIDs = askTaste.excludedGenreIDs
                            filter.maxRuntime = query.maxRuntime
                            filter.minYear = query.minYear
                            filter.maxYear = query.maxYear
                            filter.minRating = query.acclaimed ? 7.5 : 6
                            filter.minVotes = query.acclaimed ? 500 : nil
                            filter.sortByRating = query.acclaimed
                            filter.serviceIDs = services
                            filter.region = profile.region
                            filter.page = page
                            // A genre the type does not have (a horror series) would match everything: skip it.
                            if !query.genreKeys.isEmpty && filter.genreIDs.isEmpty { return [] }
                            return (try? await tmdb.discover(type, filter: filter)) ?? []
                        }
                    }
                }
                var all: [Title] = []
                for await batch in group { all += batch }
                return all
            }
            checkProviders = false
        } else {
            // "Like X" and "with X" lists come unfiltered, so apply what can be checked on a title.
            let wanted: [MediaType: Set<Int>] = [
                .movie: Set(GenreOption.all.filter { query.genreKeys.contains($0.id) }.compactMap(\.movieID)),
                .tv: Set(GenreOption.all.filter { query.genreKeys.contains($0.id) }.compactMap(\.tvID)),
            ]
            candidates = candidates.filter { title in
                guard types.contains(title.type) else { return false }
                if let genres = wanted[title.type], !genres.isEmpty, genres.isDisjoint(with: title.genreIDs) { return false }
                if let year = title.year.flatMap({ Int($0) }) {
                    if let min = query.minYear, year < min { return false }
                    if let max = query.maxYear, year > max { return false }
                }
                if query.acclaimed && title.voteAverage < 7.3 { return false }
                return true
            }
        }

        // Rank by taste, drop what was seen or hidden.
        let skip = seenOrHiddenIDs
        let tasteNow = tasteProfile
        let personal = Dictionary(recommendations.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var unique = Set<TitleID>()
        var ranked: [Recommendation] = candidates.compactMap { title in
            guard !skip.contains(title.id), askTaste.allows(title),
                  // Ruled-out genres and people stay out too, unless the request named what it wants.
                  named || tasteNow.allows(title, features: features[title.id]),
                  unique.insert(title.id).inserted else { return nil }
            var score = RecommendationEngine.baseScore(title, taste: tasteNow, features: features[title.id])
            if let rec = personal[title.id] { score += 2 + rec.score * 0.3 }
            return Recommendation(title: title, score: score, reasons: [reason], isTrending: false)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title.popularity > $1.title.popularity }

        // Lists from "like X" or "with X" still need the streaming check, title by title.
        if checkProviders {
            var onService: [Recommendation] = []
            for rec in ranked.prefix(18) {
                await loadProviders(for: rec.title)
                if (providers[rec.title.id] ?? []).contains(where: { services.contains($0.id) }) { onService.append(rec) }
            }
            ranked = onService
        }
        return AskAnswer(query: query, picks: Array(ranked.prefix(3)), more: Array(ranked.dropFirst(3).prefix(15)), titleMatches: [])
    }

    /// Example requests for the empty Ask screen, built from the user's own taste.
    var askSuggestions: [String] {
        var ideas: [String] = []
        let loved = profile.favoriteTitles.first?.name ?? watched.first { $0.rating == .up }?.title.name
        if let loved { ideas.append("Something like \(loved)") }
        let genres = GenreOption.all.filter { profile.favoriteGenreKeys.contains($0.id) }.map { $0.name.lowercased() }
        if let genre = genres.first { ideas.append("Best \(genre) movies I haven't seen") }
        ideas.append("A funny series, episodes under 30 minutes")
        if let person = profile.favoritePeople.first { ideas.append("Movies with \(person.name)") }
        if genres.count > 1 { ideas.append("A new \(genres[1]) series") }
        ideas.append("A thriller from the 90s")
        ideas.append("A feel-good movie under 2 hours")
        return Array(ideas.prefix(6))
    }
}
