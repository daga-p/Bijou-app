import XCTest
@testable import Bijou

@MainActor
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

@MainActor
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

    func testRealityShowsSurviveLowRatingsOnlyWhenChosen() {
        var profile = UserProfile()
        profile.favoriteGenreKeys = ["reality"]
        // Weighted rating about 5.4: under the usual bar of 6, over the reality bar of 5.
        let show = title(1, rating: 5.2, votes: 2000, genres: [GenreOption.realityID])
        let engine = RecommendationEngine()
        let chosen = engine.rank([Candidate(title: show, signal: .genre(GenreOption.realityName))], profile: profile, excluding: [])
        XCTAssertEqual(chosen.map(\.title.tmdbID), [1])
        let notChosen = engine.rank([Candidate(title: show, signal: .trending)], profile: UserProfile(), excluding: [])
        XCTAssertTrue(notChosen.isEmpty)
        XCTAssertEqual(GenreOption.named(forID: GenreOption.realityID, type: .tv), "Reality TV")
        XCTAssertTrue(profile.likedGenreIDs(for: .movie).isEmpty)
    }

    func testAnimationAnimeAndChildrensTitlesStayOutUnlessChosen() {
        var profile = UserProfile()
        profile.favoriteGenreKeys = ["drama"]
        let drama = title(1)
        let cartoon = title(2, genres: [16, 35])
        let family = title(3, genres: [10751, 12])
        var anime = title(4, genres: [16, 18])
        anime.originalLanguage = "ja"
        let candidates = [drama, cartoon, family, anime].map { Candidate(title: $0, signal: .trending) }
        let engine = RecommendationEngine()
        XCTAssertEqual(engine.rank(candidates, profile: profile, excluding: []).map(\.title.tmdbID), [1])

        profile.favoriteGenreKeys = ["drama", "animation"]
        XCTAssertEqual(Set(engine.rank(candidates, profile: profile, excluding: []).map(\.title.tmdbID)), [1, 2])
        profile.favoriteGenreKeys = ["drama", "anime", "family"]
        XCTAssertEqual(Set(engine.rank(candidates, profile: profile, excluding: []).map(\.title.tmdbID)), [1, 3, 4])

        // A thumbs up on a cartoon opens animation up without the quiz.
        profile.favoriteGenreKeys = ["drama"]
        let loved = WatchedItem(title: cartoon, source: .manual, lastWatched: nil, count: 1, rating: .up)
        XCTAssertTrue(TasteFilter(profile: profile, watched: [loved]).allows(title(9, genres: [16])))
    }

    func testRepeatedDislikesPushAGenreDown() {
        let horror = title(1, rating: 7.6, genres: [27]), drama = title(2, rating: 7.5, genres: [18])
        let candidates = [Candidate(title: horror, signal: .trending), Candidate(title: drama, signal: .trending)]
        let engine = RecommendationEngine()
        XCTAssertEqual(engine.rank(candidates, profile: UserProfile(), excluding: []).first?.title.tmdbID, 1)
        let disliked = [title(7, genres: [27]), title(8, genres: [27])]
        let ranked = engine.rank(candidates, profile: UserProfile(), excluding: [], disliked: disliked)
        XCTAssertEqual(ranked.first?.title.tmdbID, 2)
        XCTAssertLessThan(ranked[1].matchPercent, ranked[0].matchPercent)
    }

    func testRuledOutGenresAndPeopleNeverAppear() {
        var profile = UserProfile()
        profile.dislikedGenreKeys = ["horror"]
        profile.dislikedPeople = [Person(id: 99, name: "Someone", profilePath: nil, department: nil)]
        let horror = title(1, rating: 9, genres: [27, 53]), drama = title(2), starring = title(3)
        let candidates = [horror, drama, starring].map { Candidate(title: $0, signal: .similarTo("X")) }
        let features = [starring.id: TitleFeatures(cast: [.init(id: 99, name: "Someone")])]
        let ranked = RecommendationEngine().rank(candidates, taste: TasteProfile(profile: profile),
                                                 features: features, excluding: [])
        XCTAssertEqual(ranked.map(\.title.tmdbID), [2])
    }

    func testThemesAndCastOfLovedTitlesLiftSimilarOnes() {
        var taste = TasteProfile(profile: UserProfile())
        let loved = title(10, genres: [80])
        let heist = TitleFeatures(keywords: [.init(id: 10051, name: "heist")], cast: [.init(id: 5, name: "Lead Actor")])
        taste.add(loved, features: heist, weight: TasteProfile.Evidence.loved)
        let match = title(1, rating: 7.0, genres: [80]), plain = title(2, rating: 7.0, genres: [80])
        XCTAssertGreaterThan(taste.affinity(for: match, features: heist), taste.affinity(for: plain, features: TitleFeatures()))
        let ranked = RecommendationEngine().rank(
            [Candidate(title: plain, signal: .trending), Candidate(title: match, signal: .trending)],
            taste: taste, features: [match.id: heist, plain.id: TitleFeatures()], excluding: [])
        XCTAssertEqual(ranked.first?.title.tmdbID, 1)
        XCTAssertEqual(ranked.first?.reasons.first, "You like heist stories")
        XCTAssertEqual(taste.topKeywords(3).map(\.id), [10051])
    }

    func testFewVotesCountForLessThanManyVotes() {
        let obscure = title(1, rating: 9.0, votes: 20), proven = title(2, rating: 8.0, votes: 20000)
        XCTAssertLessThan(RecommendationEngine.weightedRating(obscure), RecommendationEngine.weightedRating(proven))
    }

    func testTopPicksAreVaried() {
        func rec(_ id: Int, _ score: Double, _ genres: [Int]) -> Recommendation {
            Recommendation(title: title(id, genres: genres), score: score, reasons: ["r\(id)"], isTrending: false)
        }
        let ranked = [rec(1, 0.80, [27]), rec(2, 0.79, [27]), rec(3, 0.78, [35])]
        XCTAssertEqual(RecommendationEngine.diversified(ranked).map(\.title.tmdbID), [1, 3, 2])
    }

    func testOldProfilesStillLoad() throws {
        let json = #"{"favoriteGenreKeys":["drama"],"favoritePeople":[],"favoriteTitles":[],"serviceIDs":[8],"region":"ES","onboarded":true}"#
        let profile = try JSONDecoder().decode(UserProfile.self, from: Data(json.utf8))
        XCTAssertTrue(profile.onboarded)
        XCTAssertEqual(profile.region, "ES")
        XCTAssertTrue(profile.dislikedGenreKeys.isEmpty)
        XCTAssertTrue(profile.dislikedPeople.isEmpty)
    }

    func testTrendingOutsideChosenGenresRanksBelowAMatch() {
        var profile = UserProfile()
        profile.favoriteGenreKeys = ["drama"]
        let offTaste = title(1, rating: 7.9, genres: [27]), match = title(2, rating: 7.0, genres: [18])
        let ranked = RecommendationEngine().rank(
            [Candidate(title: offTaste, signal: .trending), Candidate(title: match, signal: .trending)],
            profile: profile, excluding: [])
        XCTAssertEqual(ranked.first?.title.tmdbID, 2)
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

@MainActor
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
    func testThumbsDownOnAPickOnlyRemovesIt() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        store.watched = []
        store.hidden = []
        let title = Title(type: .movie, tmdbID: 424242, name: "Some Pick", overview: "", posterPath: nil, backdropPath: nil,
                          year: "2024", genreIDs: [18], voteAverage: 7, voteCount: 500, popularity: 10)
        store.trending = [title]
        store.rate(title, .down)
        XCTAssertFalse(store.watchedIDs.contains(title.id))
        XCTAssertTrue(store.hiddenIDs.contains(title.id))
        XCTAssertTrue(store.trending.isEmpty)
        XCTAssertEqual(store.rating(for: title.id), .down)
        // The same thumb again brings it back.
        store.rate(title, .down)
        XCTAssertFalse(store.hiddenIDs.contains(title.id))
        XCTAssertNil(store.rating(for: title.id))
        // On a title that is in the history, thumbs down stays a rating.
        store.markWatched(title)
        store.rate(title, .down)
        XCTAssertTrue(store.watchedIDs.contains(title.id))
        XCTAssertEqual(store.rating(for: title.id), .down)
        store.removeWatched(title.id)
        store.trending = []
        store.save()
    }

    @MainActor
    func testWhereToWatchTagAlwaysHasAnAnswer() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        let title = Title(type: .movie, tmdbID: 515151, name: "Untagged", overview: "", posterPath: nil, backdropPath: nil,
                          year: "2024", genreIDs: [18], voteAverage: 7, voteCount: 500, popularity: 10)
        // Nothing looked up yet: the tag says it is checking, it is never absent.
        XCTAssertEqual(store.availability(for: title), .loading)
    }

    func testPlatformNamesAreShortened() {
        XCTAssertEqual(AppStore.shortPlatformName("Amazon Prime Video"), "Prime Video")
        XCTAssertEqual(AppStore.shortPlatformName("Disney Plus"), "Disney+")
        XCTAssertEqual(AppStore.shortPlatformName("Netflix Standard with Ads"), "Netflix")
        XCTAssertEqual(AppStore.shortPlatformName("HBO Max"), "HBO Max")
    }
}

private func makeTitle(_ id: Int, _ type: MediaType = .movie, name: String? = nil, rating: Double = 7.5,
                       genres: [Int] = [35], year: String = "2024") -> Title {
    Title(type: type, tmdbID: id, name: name ?? "T\(id)", overview: "", posterPath: nil, backdropPath: nil,
          year: year, genreIDs: genres, voteAverage: rating, voteCount: 1000, popularity: Double(id))
}

@MainActor
final class HistoryImportTests: XCTestCase {
    func testLetterboxdRatingsBecomeThumbs() {
        let csv = """
        Date,Name,Year,Letterboxd URI,Rating
        2024-05-01,Past Lives,2023,https://boxd.it/a,4.5
        2024-05-02,Morbius,2022,https://boxd.it/b,1.5
        2024-05-03,Dune,2021,https://boxd.it/c,3
        """
        let parsed = HistoryImport.parse(csv, fileName: "ratings.csv")
        XCTAssertEqual(parsed?.format, .letterboxd)
        XCTAssertEqual(parsed?.isWatchlist, false)
        XCTAssertEqual(parsed?.entries.map(\.name), ["Past Lives", "Morbius", "Dune"])
        XCTAssertEqual(parsed?.entries.map(\.rating), [.up, .down, nil])
        XCTAssertEqual(parsed?.entries.first?.year, "2023")
        XCTAssertNotNil(parsed?.entries.first?.date)
    }

    func testLetterboxdWatchlistGoesToLater() {
        let csv = "Date,Name,Year,Letterboxd URI\n2024-05-01,Anora,2024,https://boxd.it/a\n"
        XCTAssertEqual(HistoryImport.parse(csv, fileName: "watchlist.csv")?.isWatchlist, true)
    }

    func testIMDbKeepsIdsAndSkipsEpisodes() {
        let csv = """
        Const,Your Rating,Date Rated,Title,Original Title,URL,Title Type,IMDb Rating,Runtime (mins),Year,Genres
        tt15239678,9,2024-03-10,Dune: Part Two,Dune: Part Two,https://www.imdb.com/title/tt15239678,Movie,8.5,166,2024,"Action, Adventure"
        tt11280740,8,2024-03-11,Severance,Severance,https://www.imdb.com/title/tt11280740,TV Series,8.7,,2022,Drama
        tt0000001,3,2024-03-12,Some Episode,Some Episode,https://www.imdb.com/title/tt0000001,TV Episode,7.0,,2022,Drama
        """
        let parsed = HistoryImport.parse(csv)
        XCTAssertEqual(parsed?.format, .imdb)
        XCTAssertEqual(parsed?.entries.map(\.imdbID), ["tt15239678", "tt11280740"])
        XCTAssertEqual(parsed?.entries.map(\.type), [.movie, .tv])
        XCTAssertEqual(parsed?.entries.map(\.rating), [.up, .up])
    }

    func testTVTimeCountsEpisodesPerShow() {
        let csv = """
        tv_show_name,episode_season_number,episode_number,created_at
        Severance,1,1,2024-01-01 20:00:00
        Severance,1,2,2024-01-02 20:00:00
        The Bear,1,1,2024-02-01 20:00:00
        """
        let parsed = HistoryImport.parse(csv)
        XCTAssertEqual(parsed?.format, .tvTime)
        XCTAssertEqual(parsed?.entries.map(\.name), ["Severance", "The Bear"])
        XCTAssertEqual(parsed?.entries.first?.count, 2)
        XCTAssertEqual(parsed?.entries.first?.type, .tv)
    }

    func testNetflixIsStillRecognised() {
        let parsed = HistoryImport.parse("Title,Date\n\"Glass Onion: A Knives Out Mystery\",11/02/24\n")
        XCTAssertEqual(parsed?.format, .netflix)
        XCTAssertEqual(parsed?.entries.first?.type, .movie)
    }

    func testBestMatchPrefersTypeThenYear() {
        let hits = [makeTitle(1, .tv, year: "2021"), makeTitle(2, .movie, year: "1984"), makeTitle(3, .movie, year: "2021")]
        let entry = HistoryImport.Entry(name: "Dune", year: "2021", type: .movie)
        XCTAssertEqual(HistoryImport.bestMatch(for: entry, in: hits)?.tmdbID, 3)
    }
}

@MainActor
final class DuetTests: XCTestCase {
    func testInviteSurvivesBeingPastedInsideAMessage() {
        let deck = [TitleID(type: .movie, id: 603), TitleID(type: .tv, id: 1399), TitleID(type: .movie, id: 27205)]
        let invite = DuetInvite(deck: deck, likes: [deck[0], deck[2]])
        let code = DuetCodec.encode(invite)
        XCTAssertEqual(DuetCodec.decode("Pick something with me!\n\n\(code)\n"), invite)
        XCTAssertEqual(DuetCodec.url(for: invite).flatMap { DuetCodec.decode($0.absoluteString) }, invite)
        XCTAssertNil(DuetCodec.decode("hello"))
    }

    func testMatchesAndCloseCalls() {
        let deck = [makeTitle(1, rating: 6), makeTitle(2, rating: 9), makeTitle(3, rating: 8)]
        let first: Set<TitleID> = [deck[0].id, deck[1].id]
        let second: Set<TitleID> = [deck[1].id, deck[2].id]
        XCTAssertEqual(DuetMatcher.matches(deck: deck, first: first, second: second).map(\.tmdbID), [2])
        XCTAssertEqual(DuetMatcher.closeCalls(deck: deck, first: first, second: second).map(\.tmdbID), [3, 1])
    }
}

@MainActor
final class AskParserTests: XCTestCase {
    func testGenresTypeAndLength() {
        let query = AskParser.parse("A funny thriller movie under 2 hours")
        XCTAssertEqual(query.type, .movie)
        XCTAssertEqual(Set(query.genreKeys), ["comedy", "thriller"])
        XCTAssertEqual(query.maxRuntime, 120)
    }

    func testEpisodesUnderThirtyMinutes() {
        let query = AskParser.parse("A funny series, episodes under 30 minutes")
        XCTAssertEqual(query.type, .tv)
        XCTAssertEqual(query.maxRuntime, 30)
    }

    func testDecadeAndAcclaimed() {
        let query = AskParser.parse("best thrillers from the 90s")
        XCTAssertEqual(query.minYear, 1990)
        XCTAssertEqual(query.maxYear, 1999)
        XCTAssertTrue(query.acclaimed)
        XCTAssertEqual(query.genreKeys, ["thriller"])
    }

    func testSimilarToAndPerson() {
        XCTAssertEqual(AskParser.parse("Something like Severance but funnier").similarTo, "Severance")
        XCTAssertEqual(AskParser.parse("Movies with Florence Pugh").person, "Florence Pugh")
        XCTAssertNil(AskParser.parse("I'd like a comedy").similarTo)
    }

    func testServicesAndPlainTitle() {
        XCTAssertEqual(AskParser.parse("a drama on Netflix").serviceIDs, [8])
        XCTAssertTrue(AskParser.parse("something on my services").onlyMyServices)
        XCTAssertTrue(AskParser.parse("Severance").isEmpty)
    }

    func testSummaryReadsNaturally() {
        XCTAssertEqual(AskParser.parse("funny movie under 2 hours").summary, "Comedy movies under 2 hours")
    }
}

@MainActor
final class PrismTests: XCTestCase {
    func testPicksThreeAndShuffleGivesNewOnes() {
        let candidates = (1...8).map { makeTitle($0, rating: 6 + Double($0) * 0.3) }
        let choice = PrismChoice(mood: .light, time: .twoHours)
        let first = PrismEngine.pick(from: candidates, choice: choice, profile: UserProfile(), personal: [],
                                     later: [], excluding: [candidates[7].id])
        XCTAssertEqual(first.map(\.title.tmdbID), [7, 6, 5])
        let second = PrismEngine.pick(from: candidates, choice: choice, profile: UserProfile(), personal: [],
                                      later: [], excluding: [candidates[7].id], shown: Set(first.map(\.id)))
        XCTAssertEqual(second.map(\.title.tmdbID), [4, 3, 2])
    }

    func testFeelSomethingPutsRomanticComediesFirst() {
        let romCom = makeTitle(1, rating: 7.0, genres: [35, 10749])
        let drama = makeTitle(2, rating: 8.4, genres: [18])
        let thriller = makeTitle(3, rating: 8.8, genres: [10749, 53])
        let gems = PrismEngine.pick(from: [drama, thriller, romCom], choice: PrismChoice(mood: .moving, time: .twoHours),
                                    profile: UserProfile(), personal: [], later: [], excluding: [])
        XCTAssertEqual(gems.map(\.title.tmdbID), [1, 2])
        XCTAssertTrue(Mood.moving.fits(romCom))
        XCTAssertFalse(Mood.moving.fits(drama))
    }

    func testNoMoodOffersChildrensTitlesByDefault() {
        let kids = makeTitle(1, rating: 8.9, genres: [35, 10751, 16])
        let comedy = makeTitle(2, rating: 7.0, genres: [35])
        for mood in [Mood.light, .cosy] {
            let gems = PrismEngine.pick(from: [kids, comedy], choice: PrismChoice(mood: mood, time: .twoHours),
                                        profile: UserProfile(), personal: [], later: [], excluding: [])
            XCTAssertEqual(gems.map(\.title.tmdbID), [2])
        }
        XCTAssertEqual(PrismChoice(mood: .guilty, time: .twoHours).types, [.tv])
        XCTAssertEqual(PrismChoice(mood: .light, time: .twoHours).types, [.movie])
        XCTAssertEqual(Mood.guilty.genreIDs(for: .tv), [GenreOption.realityID])
        for mood in Mood.allCases {
            for type in [MediaType.movie, .tv] {
                XCTAssertFalse(mood.genreIDs(for: type).isEmpty)
                XCTAssertTrue(mood.genreIDs(for: type).isDisjoint(with: [16, 10751, 10762]))
                XCTAssertTrue(mood.genreIDs(for: type).isDisjoint(with: mood.excludedGenreIDs(for: type)))
            }
        }
    }

    func testLaterListWins() {
        let candidates = [makeTitle(1, rating: 8.5), makeTitle(2, rating: 7)]
        let gems = PrismEngine.pick(from: candidates, choice: PrismChoice(mood: .light, time: .twoHours),
                                    profile: UserProfile(), personal: [], later: [candidates[1].id], excluding: [])
        XCTAssertEqual(gems.first?.title.tmdbID, 2)
        XCTAssertEqual(gems.first?.reason, "From your Later list")
    }
}

@MainActor
final class NotForMeTests: XCTestCase {
    @MainActor
    func testHideRemovesEverywhereAndUndoRestores() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        store.hidden = []
        store.watched = []
        let title = makeTitle(42)
        store.trending = [makeTitle(1), title]
        store.watchlist = [title]
        store.hide(title)
        XCTAssertTrue(store.hiddenIDs.contains(title.id))
        XCTAssertFalse(store.watchedIDs.contains(title.id))
        XCTAssertEqual(store.trending.map(\.tmdbID), [1])
        XCTAssertTrue(store.watchlist.isEmpty)
        store.unhide(title)
        XCTAssertFalse(store.hiddenIDs.contains(title.id))
        XCTAssertEqual(store.trending.map(\.tmdbID), [1, 42])
        XCTAssertEqual(store.watchlist.map(\.tmdbID), [42])
        store.watchlist = []
        store.save()
    }
}

@MainActor
final class EpisodeAlertTests: XCTestCase {
    func testSeasonStartAndEpisodeWording() {
        let show = makeTitle(95396, .tv, name: "Severance")
        let premiere = UpcomingEpisode(show: show, season: 3, episode: 1, name: nil, airDate: .now)
        XCTAssertEqual(EpisodeAlerts.text(for: premiere).body, "Season 3 of Severance starts today")
        let later = UpcomingEpisode(show: show, season: 3, episode: 4, name: "The Board", airDate: .now)
        XCTAssertEqual(EpisodeAlerts.text(for: later).title, "Severance")
        XCTAssertEqual(EpisodeAlerts.text(for: later).body, "Season 3, episode 4 is out today: The Board")
    }
}

@MainActor
final class LaterTests: XCTestCase {
    func testSorting() {
        let a = makeTitle(1, name: "Zodiac", rating: 7.7)
        let b = makeTitle(2, name: "arrival", rating: 7.9)
        let c = makeTitle(3, .tv, name: "Mad Men", rating: 8.6)
        let now = Date.now
        let dates = [AppStore.key(for: a.id): now.addingTimeInterval(-300),
                     AppStore.key(for: b.id): now.addingTimeInterval(-100),
                     AppStore.key(for: c.id): now.addingTimeInterval(-200)]
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .newest, dates: dates).map(\.tmdbID), [2, 3, 1])
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .oldest, dates: dates).map(\.tmdbID), [1, 3, 2])
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .rating, dates: dates).map(\.tmdbID), [3, 2, 1])
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .name, dates: dates).map(\.tmdbID), [2, 3, 1])
        // Without dates the stored order (newest first) is kept.
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .newest, dates: [:]).map(\.tmdbID), [1, 2, 3])
        XCTAssertEqual(LaterList.sorted([a, b, c], by: .oldest, dates: [:]).map(\.tmdbID), [3, 2, 1])
    }

    func testPickPrefersMyServicesAndSkipsShown() {
        let a = makeTitle(1), b = makeTitle(2), c = makeTitle(3)
        for _ in 0..<20 {
            XCTAssertEqual(LaterList.pick(from: [a, b, c], preferred: [b.id], excluding: [])?.tmdbID, 2)
        }
        XCTAssertEqual(LaterList.pick(from: [a, b, c], preferred: [b.id], excluding: [b.id, a.id])?.tmdbID, 3)
        XCTAssertNil(LaterList.pick(from: [a, b], preferred: [], excluding: [a.id, b.id]))
    }

    @MainActor
    func testSavingRecordsDateAndRemovingClearsIt() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        let title = makeTitle(777)
        store.watchlist = []
        store.laterDates = [:]
        store.toggleWatchlist(title)
        XCTAssertNotNil(store.savedDate(for: title))
        XCTAssertEqual(AppStore.key(for: title.id), "movie-777")
        store.toggleWatchlist(title)
        XCTAssertNil(store.savedDate(for: title))
        XCTAssertTrue(store.watchlist.isEmpty)
    }

    @MainActor
    func testOnlyMyServicesNeedsServices() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        let servicesBefore = store.profile.serviceIDs
        let switchBefore = store.onlyMyServices
        store.onlyMyServices = true
        store.profile.serviceIDs = []
        XCTAssertFalse(store.filtersToMyServices)
        store.profile.serviceIDs = [8]
        XCTAssertTrue(store.filtersToMyServices)
        store.profile.serviceIDs = servicesBefore
        store.onlyMyServices = switchBefore
    }

    func testCountryServicesArePopularFirstWithoutShopsOrAddOns() {
        typealias Listing = StreamingService.Listing
        let services = StreamingService.ranked([
            Listing(id: 149, name: "Movistar Plus+", priority: 6),
            Listing(id: 2, name: "Apple TV Store", priority: 1),
            Listing(id: 8, name: "Netflix", priority: 0),
            Listing(id: 1796, name: "Netflix Standard with Ads", priority: 2),
            Listing(id: 63, name: "Filmin", priority: 9),
            Listing(id: 8, name: "Netflix", priority: 3),
            Listing(id: 1773, name: "SkyShowtime Amazon Channel", priority: 4),
        ])
        XCTAssertEqual(services.map(\.name), ["Netflix", "Movistar Plus+", "Filmin"])
    }

    @MainActor
    func testRemovingTheLastServiceTurnsTheSwitchOff() {
        let store = AppStore(tmdb: nil, omdb: nil, trakt: nil)
        let servicesBefore = store.profile.serviceIDs
        let switchBefore = store.onlyMyServices
        let netflix = StreamingService(id: 8, name: "Netflix")
        store.profile.serviceIDs = []
        store.toggleService(netflix)
        store.onlyMyServices = true
        XCTAssertEqual(store.profile.serviceIDs, [8])
        store.toggleService(netflix)
        XCTAssertTrue(store.profile.serviceIDs.isEmpty)
        XCTAssertFalse(store.onlyMyServices)
        XCTAssertEqual(store.service(for: 8).name, "Netflix")
        store.profile.serviceIDs = servicesBefore
        store.onlyMyServices = switchBefore
    }
}

@MainActor
final class WidgetTests: XCTestCase {
    private func title(_ id: Int, type: MediaType = .movie) -> Title {
        Title(type: type, tmdbID: id, name: "T\(id)", overview: "", posterPath: "/p\(id).jpg", backdropPath: nil,
              year: "2025", genreIDs: [18], voteAverage: 7.5, voteCount: 1000, popularity: 10)
    }

    func testLinkRoundTrip() {
        let url = WidgetShared.link(type: "tv", tmdbID: 1396)
        XCTAssertEqual(url.absoluteString, "bijou://title?type=tv&id=1396")
        let parsed = WidgetShared.parse(url)
        XCTAssertEqual(parsed?.type, "tv")
        XCTAssertEqual(parsed?.tmdbID, 1396)
    }

    func testOtherLinksAreNotTitleLinks() {
        XCTAssertNil(WidgetShared.parse(URL(string: "bijou://together?d=BIJOU-TOGETHER-abc")!))
        XCTAssertNil(WidgetShared.parse(URL(string: "bijou://title?type=book&id=3")!))
        XCTAssertNil(WidgetShared.parse(URL(string: "bijou://title?type=tv&id=-1")!))
        XCTAssertNil(WidgetShared.parse(URL(string: "https://title?type=tv&id=3")!))
    }

    func testRotationGivesEachPickATurn() {
        let picks = AppStore.widgetPicks(
            from: (1...3).map { Recommendation(title: title($0), score: 5, reasons: [], isTrending: false) },
            platform: { _ in nil })
        XCTAssertEqual(WidgetShared.rotated(picks, step: 0).map(\.tmdbID), [1, 2, 3])
        XCTAssertEqual(WidgetShared.rotated(picks, step: 1).map(\.tmdbID), [2, 3, 1])
        XCTAssertEqual(WidgetShared.rotated(picks, step: 5).map(\.tmdbID), [3, 1, 2])
        XCTAssertEqual(WidgetShared.rotated([], step: 4), [])
    }

    func testWidgetPicksCarryPlatformReasonAndPoster() {
        let recs = (1...8).map {
            Recommendation(title: title($0, type: $0 == 1 ? .tv : .movie), score: 5,
                           reasons: ["Because you liked T9"], isTrending: false, match: 90)
        }
        let picks = AppStore.widgetPicks(from: recs,
                                         platform: { $0.tmdbID == 1 ? (name: "Netflix", mine: true) : nil },
                                         posters: ["poster-tv-1.jpg"])
        XCTAssertEqual(picks.count, WidgetShared.pickCount)
        XCTAssertEqual(picks[0].platform, "Netflix")
        XCTAssertTrue(picks[0].onMyServices)
        XCTAssertEqual(picks[0].poster, "poster-tv-1.jpg")
        XCTAssertEqual(picks[0].meta, "2025 · Series")
        XCTAssertEqual(picks[0].match, "Great match")
        XCTAssertEqual(picks[0].reason, "Because you liked T9")
        XCTAssertNil(picks[1].platform)
        XCTAssertNil(picks[1].poster)
    }
}

@MainActor
final class Top100Tests: XCTestCase {
    private func title(_ id: Int, genres: [Int], language: String = "en") -> Title {
        Title(type: .tv, tmdbID: id, name: "T\(id)", overview: "", posterPath: nil, backdropPath: nil,
              year: "2020", genreIDs: genres, voteAverage: 8.5, voteCount: 5000, popularity: 10,
              originalLanguage: language)
    }

    func testThereAreTwentySevenListsWithTheOverallOneFirst() {
        let movies = TopList.lists(for: .movie), series = TopList.lists(for: .tv)
        XCTAssertEqual(movies.count, 16)
        XCTAssertEqual(series.count, 11)
        XCTAssertNil(movies[0].genreID)
        XCTAssertNil(series[0].genreID)
        XCTAssertEqual(Set((movies + series).map(\.id)).count, 27)
    }

    func testRequestSortsByRatingAndAsksForEnoughVotes() {
        let list = TopList.overall(.movie)
        let filter = list.filter(taste: .open, serviceIDs: [8], region: "ES", page: 3)
        XCTAssertTrue(filter.sortByRating)
        XCTAssertEqual(filter.minVotes, 2000)
        XCTAssertEqual(filter.serviceIDs, [8])
        XCTAssertEqual(filter.region, "ES")
        XCTAssertEqual(filter.page, 3)
        XCTAssertTrue(filter.genreIDs.isEmpty)
    }

    func testAnimeAndChildrensTitlesStayOutUnlessChosen() {
        let closed = TasteFilter(profile: UserProfile())
        let anime = title(1, genres: [16], language: "ja"), kids = title(2, genres: [10762]), drama = title(3, genres: [18])
        let overall = TopList.overall(.tv)
        XCTAssertFalse(overall.keeps(anime, taste: closed))
        XCTAssertFalse(overall.keeps(kids, taste: closed))
        XCTAssertTrue(overall.keeps(drama, taste: closed))
        XCTAssertTrue(overall.keeps(anime, taste: .open))
        XCTAssertTrue(overall.filter(taste: closed, serviceIDs: [], region: "US", page: 1)
            .excludedGenreIDs.contains(TasteFilter.animationID))
    }

    func testAnimationListShowsAnimationToEveryone() throws {
        let closed = TasteFilter(profile: UserProfile())
        let list = try XCTUnwrap(TopList.lists(for: .tv).first { $0.genreID == TasteFilter.animationID })
        XCTAssertTrue(list.keeps(title(1, genres: [16], language: "ja"), taste: closed))
        let filter = list.filter(taste: closed, serviceIDs: [], region: "US", page: 1)
        XCTAssertTrue(filter.excludedGenreIDs.isEmpty)
        XCTAssertEqual(filter.genreIDs, [TasteFilter.animationID])
    }

    func testSavedCopyIsNamedByEverythingThatChangesTheList() {
        let list = TopList.overall(.movie)
        let closed = TasteFilter(profile: UserProfile())
        let plain = list.cacheKey(taste: closed, serviceIDs: [], region: "ES")
        XCTAssertNotEqual(plain, list.cacheKey(taste: .open, serviceIDs: [], region: "ES"))
        XCTAssertNotEqual(plain, list.cacheKey(taste: closed, serviceIDs: [8, 337], region: "ES"))
        XCTAssertEqual(list.cacheKey(taste: closed, serviceIDs: [8, 337], region: "ES"), "movie-all-t000-ES-8_337")
    }

    func testSavedListsLastOneDay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recent = TopListCache.Entry(saved: now.addingTimeInterval(-3600), titles: [])
        let old = TopListCache.Entry(saved: now.addingTimeInterval(-25 * 3600), titles: [])
        XCTAssertTrue(TopListCache.isFresh(recent, now: now))
        XCTAssertFalse(TopListCache.isFresh(old, now: now))
    }

    func testHeadingNamesTheListAndItsRealLength() {
        XCTAssertEqual(TopList.overall(.tv).heading(), "Top 100 series")
        let comedy = TopList.lists(for: .movie).first { $0.name == "Comedy" }
        XCTAssertEqual(comedy?.heading(count: 63), "Top 63 Comedy movies")
    }
}
