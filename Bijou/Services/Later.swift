import Foundation

/// How the Later list can be ordered.
enum LaterSort: String, CaseIterable, Identifiable {
    case newest = "Recently added"
    case oldest = "Oldest first"
    case rating = "Highest rated"
    case name = "A to Z"

    var id: String { rawValue }
}

/// Ordering and "Pick one for me" for the Later list. Plain functions, so they are easy to test.
enum LaterList {
    /// `titles` arrive newest first (that is how the list is stored); titles without a
    /// saved date keep that order.
    static func sorted(_ titles: [Title], by sort: LaterSort, dates: [String: Date]) -> [Title] {
        let indexed = Array(titles.enumerated())
        func date(_ title: Title) -> Date { dates[AppStore.key(for: title.id)] ?? .distantPast }
        let ordered: [(offset: Int, element: Title)]
        switch sort {
        case .newest:
            ordered = indexed.sorted { a, b in
                let da = date(a.element), db = date(b.element)
                if da != db { return da > db }
                return a.offset < b.offset
            }
        case .oldest:
            ordered = indexed.sorted { a, b in
                let da = date(a.element), db = date(b.element)
                if da != db { return da < db }
                return a.offset > b.offset
            }
        case .rating:
            ordered = indexed.sorted { a, b in
                if a.element.voteAverage != b.element.voteAverage { return a.element.voteAverage > b.element.voteAverage }
                return a.offset < b.offset
            }
        case .name:
            ordered = indexed.sorted { a, b in
                let order = a.element.name.localizedCaseInsensitiveCompare(b.element.name)
                if order != .orderedSame { return order == .orderedAscending }
                return a.offset < b.offset
            }
        }
        return ordered.map(\.element)
    }

    /// One title to watch tonight. Titles in `preferred` (on the user's services) win;
    /// titles in `excluding` (already suggested) are skipped. Nil when nothing is left.
    static func pick(from titles: [Title], preferred: Set<TitleID>, excluding: Set<TitleID>) -> Title? {
        let fresh = titles.filter { !excluding.contains($0.id) }
        let best = fresh.filter { preferred.contains($0.id) }
        return best.randomElement() ?? fresh.randomElement()
    }
}
