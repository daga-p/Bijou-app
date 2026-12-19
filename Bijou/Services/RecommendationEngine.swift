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

/// Merges candidates from every source and ranks them. Pure and synchronous so it
/// can be unit tested and later swapped for a server-side model.
struct RecommendationEngine {

    func rank(_ candidates: [Candidate], profile: UserProfile, excluding seen: Set<TitleID>) -> [Recommendation] {
        var titles: [TitleID: Title] = [:]
        var signals: [TitleID: [Signal]] = [:]
        for c in candidates where !seen.contains(c.title.id) {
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
            let score = Self.score(title: title, signals: sigs, likedGenres: liked[title.type] ?? [])
            let reasons = sigs.sorted { $0.weight > $1.weight }.map(\.reason)
            return Recommendation(title: title, score: score, reasons: Array(reasons.prefix(2)),
                                  isTrending: sigs.contains(.trending))
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.title.popularity > $1.title.popularity }
    }

    static func score(title: Title, signals: [Signal], likedGenres: Set<Int>) -> Double {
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
        return score
    }
}
