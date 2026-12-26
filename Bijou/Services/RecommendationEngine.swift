import Foundation

/// Why a title was suggested. Each candidate source adds one signal.
enum Signal: Hashable {
    case similarTo(String)   // TMDB "recommendations" for a title you like or watched
    case stars(String)       // from a favourite actor's credits
    case theme(String)       // discover query on a theme (TMDB keyword) you keep liking
    case genre(String)       // discover query on your genres (and services)
    case trending            // TMDB weekly trending, our first "buzz" signal

    var weight: Double {
        switch self {
        case .similarTo: 3
        case .stars: 2
        case .theme: 1.5
        case .genre: 1
        case .trending: 1
        }
    }

    var reason: String {
        switch self {
        case .similarTo(let name): "Because you liked \(name)"
        case .stars(let name): "With \(name)"
        case .theme(let name): "You like \(name) stories"
        case .genre(let name): "Popular in \(name)"
        case .trending: "Trending this week"
        }
    }
}

struct Candidate {
    let title: Title
    let signal: Signal
}

struct Recommendation: Identifiable, Hashable {
    let title: Title
    let score: Double
    let reasons: [String]
    let isTrending: Bool
    /// How well the title fits the user's taste, 40 to 99. Set by the taste engine.
    var match: Int? = nil

    var id: TitleID { title.id }

    /// The "match" figure. Lists that rank without the taste engine derive it from the score.
    var matchPercent: Int { match ?? min(99, max(60, Int((72 + score * 2.2).rounded()))) }
}

/// What must never be suggested unless the user asked for it: animation, anime and
/// children's titles. They open up when the user picks the genre in the quiz, or
/// puts such a title in favourites or gives it a thumbs up.
struct TasteFilter: Equatable {
    static let animationID = 16
    static let familyID = 10751
    static let kidsID = 10762

    var allowsAnimation = false
    var allowsAnime = false
    var allowsFamily = false

    /// Lets everything through. For requests that name what they want, such as Ask Bijou.
    static let open = TasteFilter(allowsAnimation: true, allowsAnime: true, allowsFamily: true)

    init(allowsAnimation: Bool, allowsAnime: Bool, allowsFamily: Bool) {
        self.allowsAnimation = allowsAnimation
        self.allowsAnime = allowsAnime
        self.allowsFamily = allowsFamily
    }

    init(profile: UserProfile, watched: [WatchedItem] = []) {
        let loved = profile.favoriteTitles + watched.filter { $0.rating == .up }.map(\.title)
        let keys = profile.favoriteGenreKeys
        allowsAnimation = keys.contains("animation") || loved.contains { $0.isAnimation && !$0.isAnime }
        allowsAnime = keys.contains("anime") || loved.contains { $0.isAnime }
        allowsFamily = keys.contains("family") || loved.contains { $0.isForChildren }
    }

    func allows(_ title: Title) -> Bool {
        if title.isForChildren && !allowsFamily { return false }
        if title.isAnime { return allowsAnime }
        if title.isAnimation { return allowsAnimation }
        return true
    }

    /// Genres to leave out of a TMDB discover query. Anime can't be told apart by
    /// genre, so results still go through `allows`.
    var excludedGenreIDs: Set<Int> {
        var ids: Set<Int> = []
        if !allowsAnimation && !allowsAnime { ids.insert(Self.animationID) }
        if !allowsFamily { ids.formUnion([Self.familyID, Self.kidsID]) }
        return ids
    }
}

/// One trait a title can have and a person can like or dislike.
enum Feature: Hashable {
    /// A quiz genre key ("comedy"), shared by movies and series.
    case genre(String)
    /// A TMDB keyword: a theme such as heist, slow burn or time travel.
    case keyword(Int)
    /// An actor, director or creator.
    case person(Int)
}

/// Everything Bijou knows about one person's taste: a weight per feature (positive is
/// liked, negative is disliked) and the rules that are never broken.
struct TasteProfile {
    private(set) var weights: [Feature: Double] = [:]
    private(set) var names: [Feature: String] = [:]
    var filter = TasteFilter(allowsAnimation: false, allowsAnime: false, allowsFamily: false)
    var blockedGenres: [MediaType: Set<Int>] = [:]
    var blockedPeople: Set<Int> = []

    /// How much each kind of evidence moves the features of a title.
    enum Evidence {
        static let loved = 3.0          // favourite or thumbs up
        static let saved = 1.0          // on the Later list
        static let watched = 0.5        // seen, no rating: history can be someone else's
        static let hidden = -2.0        // Not for me, or thumbs down on a pick
        static let disliked = -3.0      // watched and thumbs down
        static let quizGenre = 2.0
        static let quizPerson = 3.0
    }

    init() {}

    /// The quiz answers. Titles are added afterwards with `add`.
    init(profile: UserProfile, watched: [WatchedItem] = []) {
        filter = TasteFilter(profile: profile, watched: watched)
        blockedGenres = [.movie: profile.dislikedGenreIDs(for: .movie), .tv: profile.dislikedGenreIDs(for: .tv)]
        blockedPeople = Set(profile.dislikedPeople.map(\.id))
        for key in profile.favoriteGenreKeys where !profile.dislikedGenreKeys.contains(key) {
            bump(.genre(key), by: Evidence.quizGenre, name: GenreOption.all.first { $0.id == key }?.name)
        }
        for person in profile.favoritePeople where !blockedPeople.contains(person.id) {
            bump(.person(person.id), by: Evidence.quizPerson, name: person.name)
        }
    }

    var isEmpty: Bool { weights.isEmpty }

    func weight(of feature: Feature) -> Double { weights[feature] ?? 0 }

    private mutating func bump(_ feature: Feature, by amount: Double, name: String?) {
        weights[feature, default: 0] += amount
        if let name, names[feature] == nil { names[feature] = name }
    }

    static func genreKeys(of title: Title) -> Set<String> {
        Set(title.genreIDs.flatMap { GenreOption.keys(forID: $0, type: title.type) })
    }

    /// Records that the user liked (positive weight) or disliked (negative) a title.
    /// Genres move in full; themes and people move less, because one title has many.
    mutating func add(_ title: Title, features: TitleFeatures?, weight: Double) {
        for key in Self.genreKeys(of: title) {
            bump(.genre(key), by: weight, name: GenreOption.all.first { $0.id == key }?.name)
        }
        guard let features else { return }
        for keyword in features.keywords.prefix(15) { bump(.keyword(keyword.id), by: weight * 0.5, name: keyword.name) }
        for person in features.cast.prefix(6) { bump(.person(person.id), by: weight * 0.4, name: person.name) }
        for person in features.directors { bump(.person(person.id), by: weight * 0.6, name: person.name) }
    }

    /// The rules: nothing from a ruled-out genre, nobody ruled out in the leading cast or
    /// directing, and no animation or children's title unless the user asked for those.
    func allows(_ title: Title, features: TitleFeatures? = nil) -> Bool {
        guard filter.allows(title) else { return false }
        if let blocked = blockedGenres[title.type], !blocked.isDisjoint(with: title.genreIDs) { return false }
        if let features, !blockedPeople.isEmpty {
            if features.cast.contains(where: { blockedPeople.contains($0.id) }) { return false }
            if features.directors.contains(where: { blockedPeople.contains($0.id) }) { return false }
        }
        return true
    }

    /// Genres to leave out of a TMDB discover query for one media type.
    func excludedGenreIDs(for type: MediaType) -> Set<Int> {
        filter.excludedGenreIDs.union(blockedGenres[type] ?? [])
    }

    /// Taste match between -1 (everything the user avoids) and 1 (everything they love).
    /// Genres are averaged, so a liked genre next to a disliked one nets out. Themes and
    /// people add up, so more shared traits mean a stronger match.
    func affinity(for title: Title, features: TitleFeatures? = nil) -> Double {
        let keys = Self.genreKeys(of: title)
        var raw = keys.isEmpty ? 0 : keys.reduce(0) { $0 + weight(of: .genre($1)) } / Double(keys.count)
        if let features {
            raw += features.keywords.prefix(15).reduce(0) { $0 + weight(of: .keyword($1.id)) } * 0.5
            raw += (features.cast.prefix(6) + features.directors).reduce(0) { $0 + weight(of: .person($1.id)) } * 0.6
        }
        return raw / (4 + abs(raw))
    }

    /// The liked themes with the most weight, for theme searches.
    func topKeywords(_ count: Int) -> [(id: Int, name: String)] {
        weights.compactMap { feature, weight -> (id: Int, name: String, weight: Double)? in
            guard case .keyword(let id) = feature, weight >= 1.5, let name = names[feature] else { return nil }
            return (id: id, name: name, weight: weight)
        }
        .sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        .prefix(count)
        .map { (id: $0.id, name: $0.name) }
    }

    /// The one trait of a title the user likes most, as a short reason.
    func strongestReason(for title: Title, features: TitleFeatures?) -> String? {
        var best: (text: String, weight: Double)?
        func offer(_ text: String, _ weight: Double) {
            if weight >= 1, weight > (best?.weight ?? 0) { best = (text: text, weight: weight) }
        }
        if let features {
            for person in features.cast.prefix(6) { offer("With \(person.name)", weight(of: .person(person.id))) }
            for person in features.directors { offer("From \(person.name)", weight(of: .person(person.id))) }
            for keyword in features.keywords.prefix(15) {
                offer("You like \(keyword.name) stories", weight(of: .keyword(keyword.id)))
            }
        }
        if best == nil {
            for key in Self.genreKeys(of: title).sorted() {
                if let name = names[.genre(key)] { offer("Matches your taste in \(name.lowercased())", weight(of: .genre(key)) * 0.3) }
            }
        }
        return best?.text
    }
}

/// Merges candidates from every source and ranks them against a taste profile. Pure and
/// synchronous, so it can be unit tested and re-run on the device at any time.
struct RecommendationEngine {

    /// A candidate after merging its sources and applying the rules.
    struct Scored {
        let title: Title
        let signals: [Signal]
        let score: Double
    }

    /// Average rating pulled toward 6.8 until enough people have voted to trust it.
    static func weightedRating(_ title: Title) -> Double {
        let votes = Double(max(title.voteCount, 0)), prior = 300.0
        return (votes / (votes + prior)) * title.voteAverage + (prior / (votes + prior)) * 6.8
    }

    /// Weighted rating mapped to 0...1: 5.5 and below is 0, 8.5 and above is 1.
    static func quality(_ title: Title) -> Double {
        min(1, max(0, (weightedRating(title) - 5.5) / 3))
    }

    /// Taste and quality on one scale, for lists that are not the main picks (Prism, Ask Bijou).
    static func baseScore(_ title: Title, taste: TasteProfile, features: TitleFeatures? = nil) -> Double {
        taste.affinity(for: title, features: features) * 4 + (weightedRating(title) - 6.5) * 1.5
    }

    /// The full score: taste 55%, quality 25%, how many sources agree 15%, freshness 5%.
    static func score(_ title: Title, signals: [Signal], taste: TasteProfile, features: TitleFeatures?,
                      currentYear: Int) -> Double {
        let evidence = min(signals.reduce(0) { $0 + $1.weight }, 8) / 8
        var freshness = signals.contains(.trending) ? 0.5 : 0
        if let year = title.year.flatMap({ Int($0) }), year >= currentYear - 1 { freshness += 0.5 }
        return 0.55 * taste.affinity(for: title, features: features) + 0.25 * quality(title)
            + 0.15 * evidence + 0.05 * freshness
    }

    /// Steps 1 to 3: merge the sources, apply the rules, and order by what can be judged
    /// without loading each title's themes and cast.
    func firstPass(_ candidates: [Candidate], taste: TasteProfile, excluding seen: Set<TitleID>,
                   currentYear: Int = Calendar.current.component(.year, from: .now)) -> [Scored] {
        var titles: [TitleID: Title] = [:]
        var signals: [TitleID: [Signal]] = [:]
        for c in candidates where !seen.contains(c.title.id) && taste.allows(c.title) {
            titles[c.title.id] = c.title
            if !(signals[c.title.id]?.contains(c.signal) ?? false) {
                signals[c.title.id, default: []].append(c.signal)
            }
        }
        return titles.values.compactMap { title -> Scored? in
            let sigs = signals[title.id] ?? []
            // Poorly rated titles only stay when something the user loved points at them.
            let personal = sigs.contains { if case .similarTo = $0 { true } else { false } }
            // Reality shows rate low even when people love them, so the bar drops for someone who chose them.
            let reality = sigs.contains(.genre(GenreOption.realityName))
            if Self.weightedRating(title) < (reality ? 5.0 : personal ? 5.6 : 6.0) { return nil }
            return Scored(title: title, signals: sigs,
                          score: Self.score(title, signals: sigs, taste: taste, features: nil, currentYear: currentYear))
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title.popularity > $1.title.popularity }
    }

    /// Steps 4 and 5: score in full with themes and cast, then arrange for variety.
    func rank(_ candidates: [Candidate], taste: TasteProfile, features: [TitleID: TitleFeatures] = [:],
              excluding seen: Set<TitleID>,
              currentYear: Int = Calendar.current.component(.year, from: .now)) -> [Recommendation] {
        let scored: [(rec: Recommendation, affinity: Double)] = firstPass(candidates, taste: taste, excluding: seen,
                                                                          currentYear: currentYear).compactMap { item in
            let traits = features[item.title.id]
            // The cast is known now, so the people rule can be applied.
            guard taste.allows(item.title, features: traits) else { return nil }
            let affinity = taste.affinity(for: item.title, features: traits)
            let score = Self.score(item.title, signals: item.signals, taste: taste, features: traits, currentYear: currentYear)
            var reasons = item.signals.filter { $0 != .trending }.sorted { $0.weight > $1.weight }.map(\.reason)
            if let own = taste.strongestReason(for: item.title, features: traits), !reasons.contains(own) {
                // "Because you liked X" stays first; otherwise the user's own taste explains it best.
                let similar = item.signals.contains { if case .similarTo = $0 { true } else { false } }
                reasons.insert(own, at: similar ? min(1, reasons.count) : 0)
            }
            if reasons.isEmpty, item.signals.contains(.trending) { reasons = [Signal.trending.reason] }
            let match = min(99, max(40, Int((62 + affinity * 48).rounded())))
            let rec = Recommendation(title: item.title, score: score, reasons: Array(reasons.prefix(2)),
                                     isTrending: item.signals.contains(.trending), match: match)
            return (rec: rec, affinity: affinity)
        }
        .sorted { $0.rec.score != $1.rec.score ? $0.rec.score > $1.rec.score : $0.rec.title.popularity > $1.rec.title.popularity }

        var arranged = Self.diversified(scored.map { $0.rec })
        // One pick in five comes from just outside the user's usual taste, and says so.
        if !taste.isEmpty, arranged.count > 5,
           let outside = scored.first(where: { abs($0.affinity) < 0.08 && Self.quality($0.rec.title) >= 0.6 })?.rec,
           let from = arranged.firstIndex(where: { $0.id == outside.id }), from > 4 {
            arranged.remove(at: from)
            arranged.insert(Recommendation(title: outside.title, score: outside.score,
                                           reasons: ["Outside your usual, highly rated"],
                                           isTrending: outside.isTrending, match: outside.match), at: 4)
        }
        return arranged
    }

    /// The old entry point: builds the profile from the quiz and plain lists of titles.
    func rank(_ candidates: [Candidate], profile: UserProfile, excluding seen: Set<TitleID>,
              disliked: [Title] = [], loved: [Title] = []) -> [Recommendation] {
        var taste = TasteProfile(profile: profile)
        for title in loved { taste.add(title, features: nil, weight: TasteProfile.Evidence.loved) }
        for title in disliked { taste.add(title, features: nil, weight: TasteProfile.Evidence.hidden) }
        return rank(candidates, taste: taste, excluding: seen)
    }

    /// Reorders the best of a ranked list so that neighbours differ: each next pick is the
    /// one with the best score after a penalty for resembling the last few chosen.
    static func diversified(_ ranked: [Recommendation], window: Int = 30) -> [Recommendation] {
        var pool = Array(ranked.prefix(window))
        var out: [Recommendation] = []
        while !pool.isEmpty {
            let recent = out.suffix(3)
            var bestIndex = 0
            var bestValue = -Double.infinity
            for (index, rec) in pool.enumerated() {
                let penalty = recent.map { similarity(rec, $0) }.max() ?? 0
                let value = rec.score - 0.12 * penalty
                if value > bestValue { bestValue = value; bestIndex = index }
            }
            out.append(pool.remove(at: bestIndex))
        }
        return out + ranked.dropFirst(window)
    }

    /// 0 (nothing in common) to 1: shared genres, the same reason, the same media type.
    static func similarity(_ a: Recommendation, _ b: Recommendation) -> Double {
        let ga = Set(a.title.genreIDs), gb = Set(b.title.genreIDs)
        let union = ga.union(gb).count
        var value = union == 0 ? 0 : Double(ga.intersection(gb).count) / Double(union) * 0.6
        if let reason = a.reasons.first, reason == b.reasons.first { value += 0.25 }
        if a.title.type == b.title.type { value += 0.15 }
        return value
    }
}
