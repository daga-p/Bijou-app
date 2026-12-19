import XCTest
@testable import Bijou

final class NetflixHistoryParserTests: XCTestCase {
    func testGroupsEpisodesUnderShowAndKeepsFilms() {
        let csv = """
        Title,Date
        "Stranger Things: Season 1: Chapter Two: The Weirdo on Maple Street",12/20/24
        "Stranger Things: Season 1: Chapter One: The Vanishing of Will Byers",12/19/24
        "Glass Onion: A Knives Out Mystery",11/02/24
        "The Queen's Gambit: Limited Series: Openings",10/01/24
        """
        let entries = NetflixHistoryParser.parse(csv)
        XCTAssertEqual(entries.map(\.name), ["Stranger Things", "Glass Onion: A Knives Out Mystery", "The Queen's Gambit"])
        XCTAssertEqual(entries[0].count, 2)
        XCTAssertTrue(entries[0].isEpisode)
        XCTAssertFalse(entries[1].isEpisode)
        XCTAssertNotNil(entries[0].lastWatched)
    }

    func testCSVHandlesQuotesAndCommas() {
        let rows = NetflixHistoryParser.parseCSV("Title,Date\r\n\"Hello, \"\"World\"\"\",1/1/25\r\n")
        XCTAssertEqual(rows, [["Title", "Date"], ["Hello, \"World\"", "1/1/25"]])
    }
}

final class RecommendationEngineTests: XCTestCase {
    private func title(_ id: Int, rating: Double = 7.5, votes: Int = 1000, genres: [Int] = [18]) -> Title {
        Title(type: .movie, tmdbID: id, name: "T\(id)", overview: "", posterPath: nil, backdropPath: nil,
              year: "2024", genreIDs: genres, voteAverage: rating, voteCount: votes, popularity: 10)
    }

    func testMultipleSignalsRankHigherAndSeenIsExcluded() {
        var profile = UserProfile()
        profile.favoriteGenreKeys = ["drama"]
        let a = title(1), b = title(2), seen = title(3)
        let candidates = [
            Candidate(title: a, signal: .similarTo("X")),
            Candidate(title: a, signal: .trending),
            Candidate(title: b, signal: .genre("Drama")),
            Candidate(title: seen, signal: .similarTo("X")),
        ]
        let ranked = RecommendationEngine().rank(candidates, profile: profile, excluding: [seen.id])
        XCTAssertEqual(ranked.map(\.title.tmdbID), [1, 2])
        XCTAssertTrue(ranked[0].isTrending)
        XCTAssertEqual(ranked[0].reasons.first, "Because you liked X")
    }

    func testLowRatedTitleDropsBelowWellRated() {
        let profile = UserProfile()
        let good = title(1, rating: 8.4), bad = title(2, rating: 4.0)
        let ranked = RecommendationEngine().rank(
            [Candidate(title: bad, signal: .similarTo("X")), Candidate(title: good, signal: .genre("Drama"))],
            profile: profile, excluding: [])
        XCTAssertEqual(ranked.first?.title.tmdbID, 1)
    }
}

final class TraktDecodingTests: XCTestCase {
    func testDecodesWatchedMoviesAndShows() throws {
        let json = """
        [
          {"plays": 3, "last_watched_at": "2026-11-02T20:15:00.000Z", "last_updated_at": "2026-11-02T20:15:00.000Z",
           "movie": {"title": "Dune: Part Two", "year": 2024, "ids": {"trakt": 1, "slug": "dune", "imdb": "tt15239678", "tmdb": 693134}}},
          {"plays": 12, "last_watched_at": "2026-12-01T18:00:00Z",
           "show": {"title": "Severance", "year": 2022, "ids": {"trakt": 2, "imdb": "tt11280740", "tmdb": 95396, "tvdb": 371980}}}
        ]
        """
        let items = try TraktClient.decoder.decode([TraktClient.WatchedItem].self, from: Data(json.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].movie?.ids.tmdb, 693134)
        XCTAssertEqual(items[0].plays, 3)
        XCTAssertNotNil(items[0].lastWatchedAt)
        XCTAssertEqual(items[1].show?.ids.tmdb, 95396)
        XCTAssertNotNil(items[1].lastWatchedAt)
    }

    @MainActor
    func testReimportReplacesCountInsteadOfDoubling() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        store.watched = []
        let title = Title(type: .tv, tmdbID: 95396, name: "Severance", overview: "", posterPath: nil, backdropPath: nil,
                          year: "2022", genreIDs: [18], voteAverage: 8.4, voteCount: 3000, popularity: 50)
        store.recordImported(title, source: .trakt, count: 12, date: nil)
        store.recordImported(title, source: .trakt, count: 12, date: nil)
        XCTAssertEqual(store.watched.count, 1)
        XCTAssertEqual(store.watched.first?.count, 12)
    }

    @MainActor
    func testThumbMarksSeenAndSecondTapClearsIt() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        store.watched = []
        store.watchlist = []
        let title = Title(type: .movie, tmdbID: 693134, name: "Dune: Part Two", overview: "", posterPath: nil, backdropPath: nil,
                          year: "2024", genreIDs: [878], voteAverage: 8.2, voteCount: 5000, popularity: 80)
        store.toggleWatchlist(title)
        XCTAssertTrue(store.isInWatchlist(title))
        store.rate(title, .up)
        XCTAssertTrue(store.watchedIDs.contains(title.id))
        XCTAssertEqual(store.rating(for: title.id), .up)
        XCTAssertFalse(store.isInWatchlist(title))
        store.rate(title, .up)
        XCTAssertNil(store.rating(for: title.id))
        XCTAssertTrue(store.watchedIDs.contains(title.id))
        store.removeWatched(title.id)
    }

    @MainActor
    func testPlatformNamesAreShortened() {
        XCTAssertEqual(AppStore.shortPlatformName("Amazon Prime Video"), "Prime Video")
        XCTAssertEqual(AppStore.shortPlatformName("Disney Plus"), "Disney+")
        XCTAssertEqual(AppStore.shortPlatformName("Netflix Standard with Ads"), "Netflix")
        XCTAssertEqual(AppStore.shortPlatformName("HBO Max"), "HBO Max")
    }
}
