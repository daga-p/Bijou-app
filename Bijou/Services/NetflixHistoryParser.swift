import Foundation

/// Parses the "Download all" CSV from Netflix > Account > Profile > Viewing activity.
/// The file has two columns, `Title,Date`. Episodes look like
/// "Stranger Things: Season 1: Chapter One: The Vanishing of Will Byers".
/// Netflix has no API for this, so a file import is the only reliable route.
enum NetflixHistoryParser {

    struct Entry: Equatable {
        /// Show name for episodes, full title for films.
        let name: String
        let isEpisode: Bool
        /// How many rows (episodes or rewatches) mention it.
        let count: Int
        let lastWatched: Date?
    }

    /// Markers that start the episode part of a title.
    private static let episodeMarkers = [
        ": Season ", ": Series ", ": Limited Series", ": Miniseries", ": Part ",
        ": Volume ", ": Chapter ", ": Episode ", ": Book ", ": Collection ",
    ]

    static func parse(_ csv: String) -> [Entry] {
        let rows = parseCSV(csv)
        guard let header = rows.first else { return [] }
        let titleIndex = header.firstIndex { $0.lowercased() == "title" } ?? 0
        let dateIndex = header.firstIndex { $0.lowercased() == "date" } ?? 1

        var order: [String] = []
        var grouped: [String: (isEpisode: Bool, count: Int, last: Date?)] = [:]
        for row in rows.dropFirst() where row.count > titleIndex {
            let raw = row[titleIndex].trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            let (name, isEpisode) = split(raw)
            let date = row.count > dateIndex ? parseDate(row[dateIndex]) : nil
            if var existing = grouped[name] {
                existing.count += 1
                existing.isEpisode = existing.isEpisode || isEpisode
                if let date, existing.last.map({ date > $0 }) ?? true { existing.last = date }
                grouped[name] = existing
            } else {
                grouped[name] = (isEpisode, 1, date)
                order.append(name)
            }
        }
        return order.compactMap { name in
            grouped[name].map { Entry(name: name, isEpisode: $0.isEpisode, count: $0.count, lastWatched: $0.last) }
        }
    }

    static func split(_ title: String) -> (name: String, isEpisode: Bool) {
        let earliest = episodeMarkers
            .compactMap { title.range(of: $0)?.lowerBound }
            .min()
        if let earliest {
            return (String(title[..<earliest]), true)
        }
        return (title, false)
    }

    /// Netflix writes dates in the account's locale: 12/31/24, 31/12/2024, 2024-12-31...
    static func parseDate(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        for format in ["M/d/yy", "M/d/yyyy", "d/M/yyyy", "d.M.yyyy", "yyyy-MM-dd", "d/M/yy", "dd.MM.yy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            f.isLenient = false
            if let date = f.date(from: trimmed) { return date }
        }
        return nil
    }

    /// Minimal RFC 4180 parser: quoted fields, escaped quotes, commas and newlines in quotes.
    static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = text.makeIterator()
        var pending: Character? = nil

        func endField() { row.append(field); field = "" }
        func endRow() {
            endField()
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        }

        while let c = pending ?? chars.next() {
            pending = nil
            if inQuotes {
                if c == "\"" {
                    if let next = chars.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",": endField()
                case "\n", "\r\n", "\r": endRow()
                case "\u{FEFF}": continue // byte order mark
                default: field.append(c)
                }
            }
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}
