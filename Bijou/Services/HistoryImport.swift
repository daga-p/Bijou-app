import Foundation

/// Reads history files from other apps. One entry point: give it any CSV and it
/// works out whether it came from Netflix, Letterboxd, IMDb or TV Time.
enum HistoryImport {

    enum Format: Equatable {
        case netflix, letterboxd, imdb, tvTime, generic

        var label: String {
            switch self {
            case .netflix: "Netflix"
            case .letterboxd: "Letterboxd"
            case .imdb: "IMDb"
            case .tvTime: "TV Time"
            case .generic: "your file"
            }
        }

        var source: WatchSource {
            switch self {
            case .netflix: .netflixImport
            case .letterboxd: .letterboxd
            case .imdb: .imdb
            case .tvTime: .tvTime
            case .generic: .fileImport
            }
        }
    }

    struct Entry: Equatable {
        var name: String
        var year: String? = nil
        var type: MediaType? = nil
        var imdbID: String? = nil
        var count = 1
        var date: Date? = nil
        var rating: Rating? = nil
    }

    struct Parsed: Equatable {
        let format: Format
        /// A watchlist file goes to "Later" instead of "Seen".
        let isWatchlist: Bool
        let entries: [Entry]
    }

    static func parse(_ csv: String, fileName: String = "") -> Parsed? {
        let rows = NetflixHistoryParser.parseCSV(csv)
        guard let rawHeader = rows.first, rows.count > 1 else { return nil }
        let header = rawHeader.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let body = Array(rows.dropFirst())
        let file = fileName.lowercased()

        func column(_ names: String...) -> Int? {
            for name in names { if let i = header.firstIndex(of: name) { return i } }
            return nil
        }
        func value(_ row: [String], _ index: Int?) -> String? {
            guard let index, row.count > index else { return nil }
            let text = row[index].trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : text
        }

        // IMDb: ratings or watchlist export. Has the IMDb id, so matching is exact.
        if let const = column("const"), let title = column("title"), column("title type") != nil {
            let type = column("title type"), year = column("year")
            let rated = column("your rating"), date = column("date rated", "created")
            let isWatchlist = header.contains("position") || file.contains("watchlist")
            let entries: [Entry] = body.compactMap { row in
                guard let name = value(row, title) else { return nil }
                let kind = (value(row, type) ?? "").lowercased()
                if kind.contains("episode") || kind.contains("game") { return nil }
                let stars = value(row, rated).flatMap(Double.init)
                return Entry(name: name, year: value(row, year),
                             type: kind.contains("tv") || kind.contains("series") ? .tv : .movie,
                             imdbID: value(row, const),
                             date: value(row, date).flatMap(parseDate),
                             rating: thumb(for: stars, upFrom: 8, downTo: 4))
            }
            return Parsed(format: .imdb, isWatchlist: isWatchlist, entries: entries)
        }

        // Letterboxd: watched.csv, diary.csv, ratings.csv or watchlist.csv from the export.
        if header.contains("letterboxd uri"), let name = column("name") {
            let year = column("year"), rated = column("rating"), date = column("watched date", "date")
            var byKey: [String: Entry] = [:]
            var order: [String] = []
            for row in body {
                guard let title = value(row, name) else { continue }
                let stars = value(row, rated).flatMap(Double.init)
                let entry = Entry(name: title, year: value(row, year), type: .movie,
                                  date: value(row, date).flatMap(parseDate),
                                  rating: thumb(for: stars, upFrom: 4, downTo: 2))
                let key = title + "|" + (entry.year ?? "")
                if var existing = byKey[key] {
                    existing.count += 1 // rewatches in the diary
                    existing.rating = existing.rating ?? entry.rating
                    byKey[key] = existing
                } else {
                    byKey[key] = entry
                    order.append(key)
                }
            }
            return Parsed(format: .letterboxd, isWatchlist: file.contains("watchlist"),
                          entries: order.compactMap { byKey[$0] })
        }

        // TV Time data export: several files, one row per episode or show.
        let showColumn = column("tv_show_name", "series_name", "show_name")
        let movieColumn = column("movie_name")
        if showColumn != nil || movieColumn != nil {
            let date = column("created_at", "updated_at", "watched_at", "date")
            var byName: [String: Entry] = [:]
            var order: [String] = []
            for row in body {
                let show = value(row, showColumn), movie = value(row, movieColumn)
                guard let name = show ?? movie else { continue }
                let when = value(row, date).flatMap(parseDate)
                if var existing = byName[name] {
                    existing.count += 1
                    if let when, existing.date.map({ when > $0 }) ?? true { existing.date = when }
                    byName[name] = existing
                } else {
                    byName[name] = Entry(name: name, type: show != nil ? .tv : .movie, date: when)
                    order.append(name)
                }
            }
            return Parsed(format: .tvTime, isWatchlist: false, entries: order.compactMap { byName[$0] })
        }

        // Netflix "Viewing activity": exactly Title and Date.
        if header.count <= 2, header.first == "title" {
            let entries = NetflixHistoryParser.parse(csv).map {
                Entry(name: $0.name, type: $0.isEpisode ? .tv : .movie, count: $0.count, date: $0.lastWatched)
            }
            return Parsed(format: .netflix, isWatchlist: false, entries: entries)
        }

        // Anything else with a title column.
        if let name = column("title", "name") {
            let year = column("year"), date = column("date", "watched date")
            let entries: [Entry] = body.compactMap { row in
                value(row, name).map { Entry(name: $0, year: value(row, year), date: value(row, date).flatMap(parseDate)) }
            }
            return Parsed(format: .generic, isWatchlist: file.contains("watchlist"), entries: entries)
        }
        return nil
    }

    /// Star ratings become thumbs: high is up, low is down, the middle stays neutral.
    static func thumb(for stars: Double?, upFrom: Double, downTo: Double) -> Rating? {
        guard let stars else { return nil }
        if stars >= upFrom { return .up }
        if stars <= downTo { return .down }
        return nil
    }

    /// Dates as these apps write them: 2024-12-31, 2024-12-31 20:15:00, or Netflix's local formats.
    static func parseDate(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 10, trimmed.dropFirst(4).first == "-" {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            if let date = formatter.date(from: String(trimmed.prefix(10))) { return date }
        }
        return NetflixHistoryParser.parseDate(trimmed)
    }

    /// Picks the search hit that best fits an entry: right type first, then the right year.
    static func bestMatch(for entry: Entry, in hits: [Title]) -> Title? {
        let typed = entry.type.map { type in hits.filter { $0.type == type } } ?? hits
        let pool = typed.isEmpty ? hits : typed
        if let year = entry.year, let exact = pool.first(where: { $0.year == year }) { return exact }
        return pool.first
    }
}

extension AppStore {

    struct ImportSummary {
        let format: HistoryImport.Format
        let matched: Int
        let total: Int
        let toLater: Bool

        var message: String {
            if total == 0 { return "No titles found in that file." }
            return "\(format.label): added \(matched) of \(total) titles to \(toLater ? "Later" : "Seen")."
        }
    }

    /// Imports one history file from Netflix, Letterboxd, IMDb or TV Time.
    func importHistory(csv: String, fileName: String) async -> ImportSummary? {
        guard let tmdb, let parsed = HistoryImport.parse(csv, fileName: fileName) else { return nil }
        let entries = Array(parsed.entries.prefix(600))
        var matched = 0
        // Small batches keep us well inside TMDB's rate limits.
        for start in stride(from: 0, to: entries.count, by: 8) {
            let batch = Array(entries[start..<min(start + 8, entries.count)])
            let results = await withTaskGroup(of: (HistoryImport.Entry, Title?).self) { group in
                for entry in batch {
                    group.addTask {
                        if let imdbID = entry.imdbID, let exact = try? await tmdb.find(imdbID: imdbID) {
                            return (entry, exact)
                        }
                        let hits = (try? await tmdb.searchMulti(entry.name)) ?? []
                        return (entry, HistoryImport.bestMatch(for: entry, in: hits))
                    }
                }
                var out: [(HistoryImport.Entry, Title?)] = []
                for await result in group { out.append(result) }
                return out
            }
            for case let (entry, title?) in results {
                matched += 1
                if parsed.isWatchlist {
                    if !watchedIDs.contains(title.id), !isInWatchlist(title), !hiddenIDs.contains(title.id) {
                        watchlist.append(title)
                        laterDates[Self.key(for: title.id)] = .now
                    }
                } else {
                    recordImported(title, source: parsed.format.source, count: max(entry.count, 1),
                                   date: entry.date, rating: entry.rating)
                    watchlist.removeAll { $0.id == title.id }
                }
            }
        }
        save()
        return ImportSummary(format: parsed.format, matched: matched, total: entries.count, toLater: parsed.isWatchlist)
    }
}
