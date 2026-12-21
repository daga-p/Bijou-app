import Foundation

/// Why a title was suggested. Each candidate source adds one signal.
enum Signal: Hashable {
    case similarTo(String)   // TMDB "recommendations" for a title you like or watched
    case stars(String)       // from a favourite actor's credits
    case genre(String)       // discover query on your genres (and services)
    case trending            // TMDB weekly trending, our first "buzz" signal

    var weight: Double {
        switch self {
        case .similarTo: 3
        case .stars: 2
        case .genre: 1
        case .trending: 1
        }
    }

    var reason: String {
        switch self {
        case .similarTo(let name): "Because you liked \(name)"
        case .stars(let name): "With \(name)"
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

    var id: TitleID { title.id }

    /// The ranking score shown as a friendly "match" figure between 60 and 99.
    var matchPercent: Int { min(99, max(60, Int((72 + score * 2.2).rounded()))) }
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

/// Merges candidates from every source and ranks them. Pure and synchronous so it
/// can be unit tested and later swapped for a server-side model.
struct RecommendationEngine {

    /// `disliked` are titles the user thumbed down or hid, `loved` the ones they thumbed up or made favourites.
    func rank(_ candidates: [Candidate], profile: UserProfile, excluding seen: Set<TitleID>,
              taste: TasteFilter? = nil, disliked: [Title] = [], loved: [Title] = []) -> [Recommendation] {
        let taste = taste ?? TasteFilter(profile: profile)
        let avoided = Self.avoidedGenres(disliked: disliked, loved: loved)
        var titles: [TitleID: Title] = [:]
        var signals: [TitleID: [Signal]] = [:]
        for c in candidates where !seen.contains(c.title.id) && taste.allows(c.title) {
            titles[c.title.id] = c.title
            if !(signals[c.title.id]?.contains(c.signal) ?? false) {
                signals[c.title.id, default: []].append(c.signal)
            }
        }

        let liked: [MediaType: Set<Int>] = [
            .movie: profile.likedGenreIDs(for: .movie),
            .tv: profile.likedGenreIDs(for: .tv),
        ]

        return titles.values.map { title in
            let sigs = signals[title.id] ?? []
            let likedGenres = liked[title.type] ?? []
            var score = Self.score(title: title, signals: sigs, likedGenres: likedGenres,
                                   avoidedGenres: avoided[title.type] ?? [:])
            // Outside every genre the user chose, and nothing they liked points at it:
            // it has to earn its place on quality alone.
            let personal = sigs.contains { if case .similarTo = $0 { true } else { false } }
            if !likedGenres.isEmpty, !personal, likedGenres.isDisjoint(with: title.genreIDs) { score -= 2 }
            let reasons = sigs.sorted { $0.weight > $1.weight }.map(\.reason)
            return Recommendation(title: title, score: score, reasons: Array(reasons.prefix(2)),
                                  isTrending: sigs.contains(.trending))
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title.popularity > $1.title.popularity }
    }

    /// How strongly to steer away from each genre, learned from thumbs down and "Not for me".
    /// One dislike says little; a genre only counts once it has two more dislikes than likes.
    static func avoidedGenres(disliked: [Title], loved: [Title]) -> [MediaType: [Int: Double]] {
        var balance: [MediaType: [Int: Int]] = [:]
        for title in disliked { for genre in title.genreIDs { balance[title.type, default: [:]][genre, default: 0] += 1 } }
        for title in loved { for genre in title.genreIDs { balance[title.type, default: [:]][genre, default: 0] -= 1 } }
        return balance.mapValues { counts in
            counts.filter { $0.value >= 2 }.mapValues { min(Double($0), 5) * 0.4 }
        }
    }

    static func score(title: Title, signals: [Signal], likedGenres: Set<Int>,
                      avoidedGenres: [Int: Double] = [:]) -> Double {
        // 1. How many independent sources point at it (capped so one loud source can't dominate).
        var score = min(signals.reduce(0) { $0 + $1.weight }, 10)
        // 2. Taste match on genres.
        let overlap = Set(title.genreIDs).intersection(likedGenres).count
        score += Double(min(overlap, 3)) * 0.75
        // 3. Quality from audience ratings; few votes means we don't trust the average.
        if title.voteCount >= 50 {
            score += (title.voteAverage - 6.5) * 1.2
        } else {
            score -= 1
        }
        // 4. Genres the user keeps turning down.
        score -= min(title.genreIDs.reduce(0) { $0 + (avoidedGenres[$1] ?? 0) }, 3)
        return score
    }
}
