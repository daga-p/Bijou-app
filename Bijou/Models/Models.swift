import Foundation

enum MediaType: String, Codable, Hashable {
    case movie, tv

    var label: String { self == .movie ? "Movie" : "Series" }
}

struct TitleID: Hashable, Codable {
    let type: MediaType
    let id: Int
}

/// A movie or a series, as returned by TMDB.
struct Title: Identifiable, Hashable, Codable {
    let type: MediaType
    let tmdbID: Int
    let name: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let year: String?
    let genreIDs: [Int]
    let voteAverage: Double
    let voteCount: Int
    let popularity: Double
    /// TMDB's two-letter language code ("ja"). Missing on titles saved by older versions.
    var originalLanguage: String? = nil

    var id: TitleID { TitleID(type: type, id: tmdbID) }

    var isAnimation: Bool { genreIDs.contains(TasteFilter.animationID) }
    /// TMDB has no anime genre: anime is animation made in Japanese.
    var isAnime: Bool { isAnimation && originalLanguage == "ja" }
    var isForChildren: Bool { genreIDs.contains(TasteFilter.familyID) || genreIDs.contains(TasteFilter.kidsID) }

    func posterURL(width: Int = 342) -> URL? {
        posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w\(width)\($0)") }
    }

    func backdropURL(width: Int = 780) -> URL? {
        backdropPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w\(width)\($0)") }
    }
}

struct Person: Identifiable, Hashable, Codable {
    let id: Int
    let name: String
    let profilePath: String?
    let department: String?

    var photoURL: URL? {
        profilePath.flatMap { URL(string: "https://image.tmdb.org/t/p/w185\($0)") }
    }
}

/// TMDB uses different genre ids for movies and series, so onboarding shows one
/// friendly list and maps each entry to both.
struct GenreOption: Identifiable, Hashable {
    let id: String
    let name: String
    let movieID: Int?
    let tvID: Int?

    /// TMDB's "Reality" genre. Only series have it.
    static let realityID = 10764
    static let realityName = "Reality TV"

    static let all: [GenreOption] = [
        .init(id: "action", name: "Action", movieID: 28, tvID: 10759),
        .init(id: "adventure", name: "Adventure", movieID: 12, tvID: 10759),
        .init(id: "animation", name: "Animation", movieID: 16, tvID: 16),
        // Anime has no genre id of its own on TMDB; `TasteFilter` handles it.
        .init(id: "anime", name: "Anime", movieID: nil, tvID: nil),
        .init(id: "comedy", name: "Comedy", movieID: 35, tvID: 35),
        .init(id: "crime", name: "Crime", movieID: 80, tvID: 80),
        .init(id: "documentary", name: "Documentary", movieID: 99, tvID: 99),
        .init(id: "drama", name: "Drama", movieID: 18, tvID: 18),
        .init(id: "family", name: "Family", movieID: 10751, tvID: 10751),
        .init(id: "fantasy", name: "Fantasy", movieID: 14, tvID: 10765),
        .init(id: "history", name: "History", movieID: 36, tvID: nil),
        .init(id: "horror", name: "Horror", movieID: 27, tvID: nil),
        .init(id: "mystery", name: "Mystery", movieID: 9648, tvID: 9648),
        // Series only: dating shows, competitions and the like.
        .init(id: "reality", name: "Reality TV", movieID: nil, tvID: GenreOption.realityID),
        .init(id: "romance", name: "Romance", movieID: 10749, tvID: nil),
        .init(id: "scifi", name: "Sci-Fi", movieID: 878, tvID: 10765),
        .init(id: "thriller", name: "Thriller", movieID: 53, tvID: nil),
        .init(id: "war", name: "War & Politics", movieID: 10752, tvID: 10768),
        .init(id: "western", name: "Western", movieID: 37, tvID: 37),
    ]

    /// The quiz genres a TMDB genre id stands for. A series' "Sci-Fi & Fantasy" is both
    /// Sci-Fi and Fantasy, so taste learned from films carries over to series.
    static func keys(forID id: Int, type: MediaType) -> [String] {
        let found = all.filter { (type == .movie ? $0.movieID : $0.tvID) == id }.map(\.id)
        return found.isEmpty ? ["tmdb-\(id)"] : found
    }

    static func named(forID id: Int, type: MediaType) -> String? {
        all.first { (type == .movie ? $0.movieID : $0.tvID) == id }?.name
    }
}

/// Streaming services the user subscribes to. Ids are TMDB / JustWatch provider ids.
struct StreamingService: Identifiable, Hashable, Codable {
    let id: Int
    let name: String

    /// Shown until the list for the user's country has loaded, and when there is no connection.
    static let common: [StreamingService] = [
        .init(id: 8, name: "Netflix"),
        .init(id: 1899, name: "Max"),
        .init(id: 9, name: "Prime Video"),
        .init(id: 337, name: "Disney+"),
        .init(id: 350, name: "Apple TV+"),
        .init(id: 15, name: "Hulu"),
        .init(id: 531, name: "Paramount+"),
        .init(id: 1773, name: "SkyShowtime"),
    ]

    /// One line of TMDB's list of providers for a country. A lower priority means more popular there.
    struct Listing {
        let id: Int
        let name: String
        let priority: Int
    }

    /// Shops that rent or sell single titles (Apple TV Store, Google Play, Amazon Video,
    /// Fandango at Home, Microsoft Store, YouTube). Nobody "pays for" these as a plan.
    private static let stores: Set<Int> = [2, 3, 7, 10, 68, 192]

    /// Add-on channels sold inside another service repeat the service itself, so they are left out.
    private static func isAddOn(_ name: String) -> Bool {
        ["Amazon Channel", "Apple TV Channel", "Roku Premium Channel"].contains { name.contains($0) }
            || name.hasSuffix("with Ads")
    }

    /// The services to offer in a country, most popular first, each one once.
    static func ranked(_ listings: [Listing]) -> [StreamingService] {
        var best: [Int: Listing] = [:]
        for listing in listings where !stores.contains(listing.id) && !isAddOn(listing.name) {
            if let seen = best[listing.id], seen.priority <= listing.priority { continue }
            best[listing.id] = listing
        }
        return best.values
            .sorted { ($0.priority, $0.name) < ($1.priority, $1.name) }
            .map { StreamingService(id: $0.id, name: $0.name) }
    }
}

/// The countries Bijou offers in its country pickers (ISO codes, as TMDB uses them).
enum Country {
    static let codes = ["AR", "AT", "AU", "BE", "BG", "BR", "CA", "CH", "CL", "CO", "CZ", "DE", "DK", "EC", "EE",
                        "ES", "FI", "FR", "GB", "GR", "HK", "HR", "HU", "ID", "IE", "IN", "IT", "JP", "KR", "LT",
                        "LV", "MX", "MY", "NL", "NO", "NZ", "PE", "PH", "PL", "PT", "RO", "SE", "SG", "SK", "TH",
                        "TR", "TW", "US", "VE", "ZA"]

    static func name(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    /// Every country in the list, plus the user's own if it is missing, sorted by name.
    static func choices(including current: String) -> [String] {
        (codes.contains(current) ? codes : codes + [current]).sorted { name($0) < name($1) }
    }
}

/// What makes a title what it is beyond its genres: its themes (TMDB keywords),
/// its leading cast and who made it. Loaded once per title and kept on the device.
struct TitleFeatures: Codable, Hashable {
    struct Named: Codable, Hashable {
        let id: Int
        let name: String
    }
    var keywords: [Named] = []
    var cast: [Named] = []
    var directors: [Named] = []
}

struct UserProfile: Codable, Equatable {
    var favoriteGenreKeys: Set<String> = []
    var favoritePeople: [Person] = []
    var favoriteTitles: [Title] = []
    var serviceIDs: Set<Int> = []
    var region: String = Locale.current.region?.identifier ?? "US"
    var onboarded = false
    /// Genres the user never wants to see. A rule, not a preference.
    var dislikedGenreKeys: Set<String> = []
    /// Actors and directors the user never wants in a pick.
    var dislikedPeople: [Person] = []

    enum CodingKeys: String, CodingKey {
        case favoriteGenreKeys, favoritePeople, favoriteTitles, serviceIDs, region, onboarded
        case dislikedGenreKeys, dislikedPeople
    }

    func dislikedGenreIDs(for type: MediaType) -> Set<Int> {
        Set(GenreOption.all
            .filter { dislikedGenreKeys.contains($0.id) }
            .compactMap { type == .movie ? $0.movieID : $0.tvID })
    }

    func likedGenreIDs(for type: MediaType) -> Set<Int> {
        Set(GenreOption.all
            .filter { favoriteGenreKeys.contains($0.id) }
            .compactMap { type == .movie ? $0.movieID : $0.tvID })
    }
}

extension UserProfile {
    /// Profiles saved by earlier versions have no dislikes, so every key is optional here.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        favoriteGenreKeys = try box.decodeIfPresent(Set<String>.self, forKey: .favoriteGenreKeys) ?? []
        favoritePeople = try box.decodeIfPresent([Person].self, forKey: .favoritePeople) ?? []
        favoriteTitles = try box.decodeIfPresent([Title].self, forKey: .favoriteTitles) ?? []
        serviceIDs = try box.decodeIfPresent(Set<Int>.self, forKey: .serviceIDs) ?? []
        region = try box.decodeIfPresent(String.self, forKey: .region) ?? region
        onboarded = try box.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        dislikedGenreKeys = try box.decodeIfPresent(Set<String>.self, forKey: .dislikedGenreKeys) ?? []
        dislikedPeople = try box.decodeIfPresent([Person].self, forKey: .dislikedPeople) ?? []
    }
}

/// One-tap opinion on a title. A thumb also counts the title as seen.
enum Rating: String, Codable {
    case up, down
}

enum WatchSource: String, Codable {
    case netflixImport, manual, trakt, letterboxd, imdb, tvTime, fileImport

    var label: String {
        switch self {
        case .netflixImport: "Netflix import"
        case .manual: "Added by you"
        case .trakt: "Trakt"
        case .letterboxd: "Letterboxd import"
        case .imdb: "IMDb import"
        case .tvTime: "TV Time import"
        case .fileImport: "File import"
        }
    }
}

/// The next episode of a series the user follows.
struct UpcomingEpisode: Identifiable, Codable, Hashable {
    let show: Title
    let season: Int
    let episode: Int
    let name: String?
    let airDate: Date

    var id: TitleID { show.id }
    /// The first episode of a season gets a louder alert.
    var isSeasonStart: Bool { episode == 1 }
}

struct WatchedItem: Identifiable, Codable, Hashable {
    let title: Title
    var source: WatchSource
    var lastWatched: Date?
    /// Number of views (episodes, for a series).
    var count: Int
    /// Thumbs up or down, if the user gave one.
    var rating: Rating? = nil

    var id: TitleID { title.id }
}

// MARK: - Detail screen

struct CastMember: Identifiable, Hashable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
}

struct Review: Identifiable, Hashable {
    let id: String
    let author: String
    let content: String
    let rating: Double?
}

struct WatchProvider: Identifiable, Hashable {
    let id: Int
    let name: String
    let logoPath: String?

    var logoURL: URL? { logoPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w92\($0)") } }
}

struct WhereToWatch: Hashable {
    var link: URL?
    var stream: [WatchProvider] = []
    var rent: [WatchProvider] = []
    var buy: [WatchProvider] = []
}

struct ExternalRatings: Hashable {
    var imdb: String?
    var imdbVotes: String?
    var rottenTomatoes: String?
    var metacritic: String?
}

struct TitleDetail {
    let title: Title
    let genres: [String]
    let runtimeMinutes: Int?
    let seasons: Int?
    let imdbID: String?
    let cast: [CastMember]
    let reviews: [Review]
    let whereToWatch: WhereToWatch?
}
