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
