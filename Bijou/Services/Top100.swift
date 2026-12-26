import Foundation

/// One ranked list on the Top 100 tab: the best-rated movies or series, overall or in one genre.
struct TopList: Identifiable, Hashable {
    let type: MediaType
    /// TMDB genre id. Nil for the overall list.
    let genreID: Int?
    let name: String
    /// A title needs at least this many votes to be ranked, so a film with a handful of
    /// perfect scores can't beat a classic.
    let minVotes: Int

    var id: String { "\(type.rawValue)-\(genreID.map(String.init) ?? "all")" }

    /// How many titles a list holds.
    static let size = 100
    /// TMDB sends 20 titles a page. A few spare pages make up for titles the taste rules leave out.
    static let maxPages = 8

    static func overall(_ type: MediaType) -> TopList {
        TopList(type: type, genreID: nil, name: "All", minVotes: type == .movie ? 2000 : 500)
    }

    /// The overall list first, then one list per genre.
    static func lists(for type: MediaType) -> [TopList] {
        let genres: [(Int, String)] = type == .movie ? movieGenres : seriesGenres
        return [overall(type)] + genres.map { id, name in
            TopList(type: type, genreID: id, name: name, minVotes: minVotes(type: type, genreID: id))
        }
    }

    private static let movieGenres: [(Int, String)] = [
        (28, "Action"), (12, "Adventure"), (16, "Animation"), (35, "Comedy"), (80, "Crime"),
        (99, "Documentary"), (18, "Drama"), (10751, "Family"), (14, "Fantasy"), (27, "Horror"),
        (9648, "Mystery"), (10749, "Romance"), (878, "Sci-Fi"), (53, "Thriller"), (10752, "War"),
    ]

    private static let seriesGenres: [(Int, String)] = [
        (10759, "Action & Adventure"), (16, "Animation"), (35, "Comedy"), (80, "Crime"),
        (99, "Documentary"), (18, "Drama"), (10751, "Family"), (9648, "Mystery"),
        (10764, "Reality TV"), (10765, "Sci-Fi & Fantasy"),
    ]

    /// Documentaries and reality shows get far fewer votes than fiction.
    private static func minVotes(type: MediaType, genreID: Int) -> Int {
        if genreID == 99 || genreID == 10764 { return type == .movie ? 200 : 100 }
        return type == .movie ? 1000 : 200
    }

    /// The Animation and Family lists show everything in their genre. Every other list
    /// follows the same rule as the picks: no animation, anime or children's titles
    /// unless the person asked for them.
    var showsEverything: Bool {
        genreID == TasteFilter.animationID || genreID == TasteFilter.familyID
    }

    func keeps(_ title: Title, taste: TasteFilter) -> Bool {
        showsEverything || taste.allows(title)
    }

    /// The TMDB request for one page of this list. With services, the list is the best
    /// of what those services stream in that country.
    func filter(taste: TasteFilter, serviceIDs: Set<Int>, region: String, page: Int) -> TMDBClient.DiscoverFilter {
        var filter = TMDBClient.DiscoverFilter()
        if let genreID { filter.genreIDs = [genreID] }
        if !showsEverything { filter.excludedGenreIDs = taste.excludedGenreIDs }
        filter.minVotes = minVotes
        filter.sortByRating = true
        filter.serviceIDs = serviceIDs
        filter.region = region
        filter.page = page
        return filter
    }

    /// Names the saved copy of this list. Anything that changes the result is part of the name.
    func cacheKey(taste: TasteFilter, serviceIDs: Set<Int>, region: String) -> String {
        var key = id
        if !showsEverything {
            key += "-t\(taste.allowsAnimation ? 1 : 0)\(taste.allowsAnime ? 1 : 0)\(taste.allowsFamily ? 1 : 0)"
        }
        if !serviceIDs.isEmpty {
            key += "-\(region)-" + serviceIDs.sorted().map(String.init).joined(separator: "_")
        }
        return key
    }

    /// "Top 100 movies", "Top 100 Comedy series", or "Top 63 ..." when a list comes up short.
    func heading(count: Int = TopList.size) -> String {
        let noun = type == .movie ? "movies" : "series"
        return genreID == nil ? "Top \(count) \(noun)" : "Top \(count) \(name) \(noun)"
    }
}

/// Keeps each loaded list on the phone for a day, so opening it again is instant.
enum TopListCache {
    struct Entry: Codable {
        let saved: Date
        let titles: [Title]
    }

    static let lifetime: TimeInterval = 24 * 60 * 60

    static func isFresh(_ entry: Entry, now: Date = .now) -> Bool {
        now.timeIntervalSince(entry.saved) < lifetime
    }

    private static var folder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("top100", isDirectory: true)
    }

    private static func file(_ key: String) -> URL {
        folder.appendingPathComponent(key).appendingPathExtension("json")
    }

    static func load(_ key: String) -> Entry? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    static func save(_ titles: [Title], key: String, now: Date = .now) {
        guard let data = try? JSONEncoder().encode(Entry(saved: now, titles: titles)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: .atomic)
    }
}
