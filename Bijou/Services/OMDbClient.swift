import Foundation

/// OMDb (https://www.omdbapi.com) returns the IMDb rating, Rotten Tomatoes and
/// Metacritic scores for an IMDb id. Optional: the app works without a key.
/// Note: OMDb is a third-party service, not licensed by IMDb. Before a public
/// launch, check the terms or switch to IMDb's official (paid) API.
struct OMDbClient {
    let apiKey: String
    var session: URLSession = .shared

    static func fromBundle() -> OMDbClient? {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "OMDbAPIKey") as? String,
              !key.isEmpty, !key.hasPrefix("$(") else { return nil }
        return OMDbClient(apiKey: key)
    }

    func ratings(imdbID: String) async throws -> ExternalRatings {
        var comps = URLComponents(string: "https://www.omdbapi.com/")!
        comps.queryItems = [.init(name: "i", value: imdbID), .init(name: "apikey", value: apiKey)]
        let (data, response) = try await session.data(from: comps.url!)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw APIError.http(status) }
        let dto = try JSONDecoder().decode(DTO.self, from: data)
        func score(_ source: String) -> String? { dto.ratings?.first { $0.source == source }?.value }
        return ExternalRatings(
            imdb: dto.imdbRating.flatMap { $0 == "N/A" ? nil : $0 },
            imdbVotes: dto.imdbVotes.flatMap { $0 == "N/A" ? nil : $0 },
            rottenTomatoes: score("Rotten Tomatoes"),
            metacritic: score("Metacritic")
        )
    }

    private struct DTO: Decodable {
        struct Rating: Decodable {
            let source: String
            let value: String
            enum CodingKeys: String, CodingKey { case source = "Source", value = "Value" }
        }
        let imdbRating: String?
        let imdbVotes: String?
        let ratings: [Rating]?
        enum CodingKeys: String, CodingKey { case imdbRating, imdbVotes, ratings = "Ratings" }
    }
}
