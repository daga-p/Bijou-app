import Foundation

enum APIError: LocalizedError {
    case missingKey(String)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingKey(let name): "Missing \(name). Add it to Config/Secrets.xcconfig."
        case .http(let code): "The server answered with status \(code)."
        }
    }
}

/// Thin client for The Movie Database (https://developer.themoviedb.org).
/// TMDB gives us search, metadata, genres, cast, "more like this", user reviews,
/// trending lists and where-to-watch data (supplied to TMDB by JustWatch).
struct TMDBClient {
    let token: String
    var session: URLSession = .shared
    private let base = URL(string: "https://api.themoviedb.org/3")!

    static func fromBundle() -> TMDBClient? {
        guard let token = Bundle.main.object(forInfoDictionaryKey: "TMDBReadToken") as? String,
              !token.isEmpty, !token.hasPrefix("paste_"), !token.hasPrefix("$(") else { return nil }
        return TMDBClient(token: token)
    }

    // MARK: Public API

    func searchMulti(_ query: String) async throws -> [Title] {
        let page: Page<MediaDTO> = try await get("search/multi", ["query": query, "include_adult": "false"])
        return page.results.compactMap { $0.toTitle() }
    }

    func searchPeople(_ query: String) async throws -> [Person] {
        let page: Page<PersonDTO> = try await get("search/person", ["query": query, "include_adult": "false"])
        return page.results.map(\.person)
    }

    func recommendations(for id: TitleID) async throws -> [Title] {
        let page: Page<MediaDTO> = try await get("\(id.type.rawValue)/\(id.id)/recommendations")
        return page.results.compactMap { $0.toTitle(defaultType: id.type) }
    }

    func discover(_ type: MediaType, genreIDs: Set<Int>, excludedGenreIDs: Set<Int> = [],
                  serviceIDs: Set<Int>, region: String) async throws -> [Title] {
        var query: [String: String] = [
            "sort_by": "popularity.desc",
            "vote_count.gte": type == .movie ? "300" : "150",
            "include_adult": "false",
        ]
        if !genreIDs.isEmpty { query["with_genres"] = genreIDs.map(String.init).joined(separator: "|") }
        if !excludedGenreIDs.isEmpty { query["without_genres"] = excludedGenreIDs.sorted().map(String.init).joined(separator: ",") }
        if !serviceIDs.isEmpty {
            query["with_watch_providers"] = serviceIDs.map(String.init).joined(separator: "|")
            query["watch_region"] = region
        }
        let page: Page<MediaDTO> = try await get("discover/\(type.rawValue)", query)
        return page.results.compactMap { $0.toTitle(defaultType: type) }
    }

    /// Popular reality series. They get few votes on TMDB, so the usual vote floor
    /// would hide most of them, the well-known dating shows included.
    func realityShows(region: String) async throws -> [Title] {
        var filter = DiscoverFilter()
        filter.genreIDs = [GenreOption.realityID]
        filter.minVotes = 20
        filter.region = region
        return try await discover(.tv, filter: filter)
    }

    /// A richer discover query, used by Prism, Duet and Ask Bijou.
    struct DiscoverFilter {
        var genreIDs: Set<Int> = []
        var excludedGenreIDs: Set<Int> = []
        var minRuntime: Int? = nil
        var maxRuntime: Int? = nil
        var minYear: Int? = nil
        var maxYear: Int? = nil
        var minRating: Double? = nil
        var minVotes: Int? = nil
        var serviceIDs: Set<Int> = []
        var region = "US"
        var sortByRating = false
        /// Two-letter language code, such as "ja" for anime.
        var originalLanguage: String? = nil
        /// TMDB keyword ids (any of them), such as "heist" or "time travel".
        var keywordIDs: Set<Int> = []
        var page = 1
    }

    func discover(_ type: MediaType, filter: DiscoverFilter) async throws -> [Title] {
        var query: [String: String] = [
            "sort_by": filter.sortByRating ? "vote_average.desc" : "popularity.desc",
            "vote_count.gte": String(filter.minVotes ?? (type == .movie ? 300 : 150)),
            "include_adult": "false",
            "page": String(filter.page),
        ]
        if !filter.genreIDs.isEmpty { query["with_genres"] = filter.genreIDs.sorted().map(String.init).joined(separator: "|") }
        if !filter.excludedGenreIDs.isEmpty {
            query["without_genres"] = filter.excludedGenreIDs.sorted().map(String.init).joined(separator: ",")
        }
        if let min = filter.minRuntime { query["with_runtime.gte"] = String(min) }
        if let max = filter.maxRuntime { query["with_runtime.lte"] = String(max) }
        if let rating = filter.minRating { query["vote_average.gte"] = String(rating) }
        if let language = filter.originalLanguage { query["with_original_language"] = language }
        if !filter.keywordIDs.isEmpty { query["with_keywords"] = filter.keywordIDs.sorted().map(String.init).joined(separator: "|") }
        let dateKey = type == .movie ? "primary_release_date" : "first_air_date"
        if let year = filter.minYear { query["\(dateKey).gte"] = "\(year)-01-01" }
        if let year = filter.maxYear { query["\(dateKey).lte"] = "\(year)-12-31" }
        if !filter.serviceIDs.isEmpty {
            query["with_watch_providers"] = filter.serviceIDs.sorted().map(String.init).joined(separator: "|")
            query["watch_region"] = filter.region
        }
        let page: Page<MediaDTO> = try await get("discover/\(type.rawValue)", query)
        return page.results.compactMap { $0.toTitle(defaultType: type) }
    }

    /// Looks a title up by its IMDb id ("tt1234567"), for IMDb imports.
    func find(imdbID: String) async throws -> Title? {
        let found: FindDTO = try await get("find/\(imdbID)", ["external_source": "imdb_id"])
        if let movie = found.movieResults?.first { return movie.toTitle(defaultType: .movie) }
        return found.tvResults?.first?.toTitle(defaultType: .tv)
    }

    /// The next episode of a series that has an air date, if TMDB knows one.
    func nextEpisode(for show: Title) async throws -> UpcomingEpisode? {
        let dto: NextEpisodeDTO = try await get("tv/\(show.tmdbID)")
        guard let next = dto.nextEpisodeToAir, let raw = next.airDate else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: raw) else { return nil }
        return UpcomingEpisode(show: show, season: next.seasonNumber ?? 1, episode: next.episodeNumber ?? 1,
                               name: next.name, airDate: date)
    }

    /// Best-known titles of a person, as cast.
    func credits(for person: Person, limit: Int = 12) async throws -> [Title] {
        let credits: CombinedCreditsDTO = try await get("person/\(person.id)/combined_credits")
        return credits.cast
            .compactMap { $0.toTitle() }
            .sorted { $0.voteCount > $1.voteCount }
            .prefix(limit)
            .map { $0 }
    }

    /// What people watch this week: the first two pages, about forty titles.
    func trending() async throws -> [Title] {
        let first: Page<MediaDTO> = try await get("trending/all/week")
        // The second page is a bonus: without it the list is only shorter.
        let second: Page<MediaDTO>? = try? await get("trending/all/week", ["page": "2"])
        return (first.results + (second?.results ?? [])).compactMap { $0.toTitle() }
    }

    /// Recent releases that audiences rate 7 or higher, and that enough people have
    /// rated for the score to mean something.
    func newAndAcclaimed(days: Int = 120, excludedGenreIDs: Set<Int> = []) async throws -> [Title] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        let today = Date.now
        let from = Calendar.current.date(byAdding: .day, value: -days, to: today) ?? today
        var all: [Title] = []
        for type in [MediaType.movie, .tv] {
            let dateKey = type == .movie ? "primary_release_date" : "first_air_date"
            var query: [String: String] = [
                "sort_by": "popularity.desc",
                "vote_average.gte": "7",
                "vote_count.gte": type == .movie ? "200" : "80",
                "include_adult": "false",
                "\(dateKey).gte": formatter.string(from: from),
                "\(dateKey).lte": formatter.string(from: today),
            ]
            if !excludedGenreIDs.isEmpty {
                query["without_genres"] = excludedGenreIDs.sorted().map(String.init).joined(separator: ",")
            }
            let page: Page<MediaDTO> = try await get("discover/\(type.rawValue)", query)
            all += page.results.compactMap { $0.toTitle(defaultType: type) }
        }
        return all.sorted { $0.popularity > $1.popularity }
    }

    /// Where a title can be watched in a region, for the platform tag: the services that
    /// stream it (subscriptions first, then free ones), and whether it can be rented or bought.
    func streamProviders(for id: TitleID, region: String) async throws -> (stream: [WatchProvider], rentOrBuy: Bool) {
        let dto: DetailDTO.Providers = try await get("\(id.type.rawValue)/\(id.id)/watch/providers")
        let country = dto.results[region]
        let streaming = (country?.flatrate ?? []) + (country?.free ?? []) + (country?.ads ?? [])
        let stream = streaming.map { WatchProvider(id: $0.providerId, name: $0.providerName, logoPath: $0.logoPath) }
        let rentOrBuy = !(country?.rent ?? []).isEmpty || !(country?.buy ?? []).isEmpty
        return (stream: stream, rentOrBuy: rentOrBuy)
    }

    /// The streaming services on offer in a country, most popular first.
    func streamingServices(region: String) async throws -> [StreamingService] {
        async let movies: Page<ProviderEntryDTO> = try await get("watch/providers/movie", ["watch_region": region])
        async let series: Page<ProviderEntryDTO> = try await get("watch/providers/tv", ["watch_region": region])
        let all = try await movies.results + series.results
        return StreamingService.ranked(all.map {
            StreamingService.Listing(id: $0.providerId, name: $0.providerName,
                                     priority: $0.displayPriorities?[region] ?? $0.displayPriority ?? 999)
        })
    }

    func detail(for id: TitleID, region: String) async throws -> TitleDetail {
        let externals = id.type == .movie ? "credits,reviews,watch/providers" : "credits,reviews,watch/providers,external_ids"
        let dto: DetailDTO = try await get("\(id.type.rawValue)/\(id.id)", ["append_to_response": externals])
        return dto.toDetail(type: id.type, region: region)
    }

    /// Themes, leading cast and directors (or creators) of one title, for the taste profile.
    func features(for id: TitleID) async throws -> TitleFeatures {
        let dto: FeaturesDTO = try await get("\(id.type.rawValue)/\(id.id)", ["append_to_response": "keywords,credits"])
        let keywords = (dto.keywords?.keywords ?? dto.keywords?.results ?? []).prefix(20)
        let cast = (dto.credits?.cast ?? []).prefix(6)
        let directors = (dto.credits?.crew ?? []).filter { $0.job == "Director" }.prefix(2).map { TitleFeatures.Named(id: $0.id, name: $0.name) }
        let creators = (dto.createdBy ?? []).prefix(2).map { TitleFeatures.Named(id: $0.id, name: $0.name) }
        return TitleFeatures(keywords: keywords.map { TitleFeatures.Named(id: $0.id, name: $0.name) },
                             cast: cast.map { TitleFeatures.Named(id: $0.id, name: $0.name) },
                             directors: directors + creators)
    }

    /// Basic metadata for one title, used when importing ids from Trakt.
    func title(for id: TitleID) async throws -> Title {
        let dto: DetailDTO = try await get("\(id.type.rawValue)/\(id.id)")
        return dto.toDetail(type: id.type, region: "US").title
    }

    // MARK: Plumbing

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw APIError.http(status) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - DTOs

private struct Page<T: Decodable>: Decodable {
    let results: [T]
}

private struct ProviderEntryDTO: Decodable {
    let providerId: Int
    let providerName: String
    let displayPriority: Int?
    let displayPriorities: [String: Int]?
}

struct MediaDTO: Decodable {
    let id: Int
    let mediaType: String?
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let genreIds: [Int]?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let originalLanguage: String?

    func toTitle(defaultType: MediaType? = nil) -> Title? {
        let type: MediaType
        switch mediaType {
        case "movie": type = .movie
        case "tv": type = .tv
        case nil: guard let defaultType else { return nil }; type = defaultType
        default: return nil // "person" results from multi search
        }
        guard let displayName = title ?? name else { return nil }
        let date = releaseDate ?? firstAirDate ?? ""
        return Title(
            type: type,
            tmdbID: id,
            name: displayName,
            overview: overview ?? "",
            posterPath: posterPath,
            backdropPath: backdropPath,
            year: date.count >= 4 ? String(date.prefix(4)) : nil,
            genreIDs: genreIds ?? [],
            voteAverage: voteAverage ?? 0,
            voteCount: voteCount ?? 0,
            popularity: popularity ?? 0,
            originalLanguage: originalLanguage
        )
    }
}

private struct FeaturesDTO: Decodable {
    struct Item: Decodable { let id: Int; let name: String }
    /// Movies list keywords under "keywords", series under "results".
    struct Keywords: Decodable { let keywords: [Item]?; let results: [Item]? }
    struct Crew: Decodable { let id: Int; let name: String; let job: String? }
    struct Credits: Decodable { let cast: [Item]?; let crew: [Crew]? }
    let keywords: Keywords?
    let credits: Credits?
    let createdBy: [Item]?
}

private struct FindDTO: Decodable {
    let movieResults: [MediaDTO]?
    let tvResults: [MediaDTO]?
}

private struct NextEpisodeDTO: Decodable {
    struct Episode: Decodable {
        let airDate: String?
        let episodeNumber: Int?
        let seasonNumber: Int?
        let name: String?
    }
    let nextEpisodeToAir: Episode?
}

private struct PersonDTO: Decodable {
    let id: Int
    let name: String
    let profilePath: String?
    let knownForDepartment: String?

    var person: Person { Person(id: id, name: name, profilePath: profilePath, department: knownForDepartment) }
}

private struct CombinedCreditsDTO: Decodable {
    let cast: [MediaDTO]
}

private struct DetailDTO: Decodable {
    struct Genre: Decodable { let id: Int; let name: String }
    struct Credits: Decodable { let cast: [Cast] }
    struct Cast: Decodable { let id: Int; let name: String; let character: String?; let profilePath: String? }
    struct Reviews: Decodable { let results: [ReviewDTO] }
    struct ReviewDTO: Decodable {
        struct AuthorDetails: Decodable { let rating: Double? }
        let id: String
        let author: String
        let content: String
        let authorDetails: AuthorDetails?
    }
    struct ExternalIDs: Decodable { let imdbId: String? }
    struct Providers: Decodable { let results: [String: Country] }
    struct Country: Decodable {
        let link: String?
        let flatrate: [Provider]?
        let free: [Provider]?
        let ads: [Provider]?
        let rent: [Provider]?
        let buy: [Provider]?
    }
    struct Provider: Decodable { let providerId: Int; let providerName: String; let logoPath: String? }

    // With .convertFromSnakeCase, raw values are the camel-cased JSON keys.
    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, posterPath, backdropPath, releaseDate, firstAirDate
        case genres, voteAverage, voteCount, popularity, runtime, episodeRunTime, numberOfSeasons
        case imdbId, externalIds, credits, reviews, originalLanguage
        case watchProviders = "watch/providers"
    }

    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let genres: [Genre]?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let originalLanguage: String?
    let runtime: Int?
    let episodeRunTime: [Int]?
    let numberOfSeasons: Int?
    let imdbId: String?
    let externalIds: ExternalIDs?
    let credits: Credits?
    let reviews: Reviews?
    let watchProviders: Providers?

    func toDetail(type: MediaType, region: String) -> TitleDetail {
        let date = releaseDate ?? firstAirDate ?? ""
        let title = Title(
            type: type, tmdbID: id, name: self.title ?? name ?? "Untitled",
            overview: overview ?? "", posterPath: posterPath, backdropPath: backdropPath,
            year: date.count >= 4 ? String(date.prefix(4)) : nil,
            genreIDs: genres?.map(\.id) ?? [], voteAverage: voteAverage ?? 0,
            voteCount: voteCount ?? 0, popularity: popularity ?? 0,
            originalLanguage: originalLanguage
        )
        let mapProviders: ([Provider]?) -> [WatchProvider] = { list in
            (list ?? []).map { WatchProvider(id: $0.providerId, name: $0.providerName, logoPath: $0.logoPath) }
        }
        let country = watchProviders?.results[region]
        let whereToWatch = country.map {
            WhereToWatch(link: $0.link.flatMap(URL.init(string:)),
                         stream: mapProviders($0.flatrate),
                         rent: mapProviders($0.rent),
                         buy: mapProviders($0.buy))
        }
        return TitleDetail(
            title: title,
            genres: genres?.map(\.name) ?? [],
            runtimeMinutes: runtime ?? episodeRunTime?.first,
            seasons: numberOfSeasons,
            imdbID: imdbId ?? externalIds?.imdbId,
            cast: (credits?.cast ?? []).prefix(12).map {
                CastMember(id: $0.id, name: $0.name, character: $0.character, profilePath: $0.profilePath)
            },
            reviews: (reviews?.results ?? []).map {
                Review(id: $0.id, author: $0.author, content: $0.content, rating: $0.authorDetails?.rating)
            },
            whereToWatch: whereToWatch
        )
    }
}
