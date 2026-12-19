import Foundation

/// Watch Together (called Duet in the code): two people swipe the same cards and Bijou shows what both want.
/// There is no server. An invite carries the cards and the first person's choices.
struct DuetInvite: Equatable {
    var deck: [TitleID]
    var likes: Set<TitleID>
}

enum DuetCodec {
    static let prefix = "BIJOU-TOGETHER-"
    static let scheme = "bijou"

    /// "m603.t1399|10" packed as URL-safe base64, behind a prefix that is easy to spot in a message.
    static func encode(_ invite: DuetInvite) -> String {
        let ids = invite.deck.map { ($0.type == .movie ? "m" : "t") + String($0.id) }.joined(separator: ".")
        let bits = invite.deck.map { invite.likes.contains($0) ? "1" : "0" }.joined()
        let packed = Data((ids + "|" + bits).utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + packed
    }

    static func url(for invite: DuetInvite) -> URL? {
        URL(string: "\(scheme)://together?d=\(encode(invite))")
    }

    /// Finds an invite anywhere in a pasted message or a bijou:// link.
    static func decode(_ text: String) -> DuetInvite? {
        guard let start = text.range(of: prefix) else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        var packed = String(text[start.upperBound...].prefix { allowed.contains($0) })
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while packed.count % 4 != 0 { packed.append("=") }
        guard let data = Data(base64Encoded: packed), let raw = String(data: data, encoding: .utf8) else { return nil }
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let deck: [TitleID] = parts[0].split(separator: ".").compactMap { token in
            guard let kind = token.first, let id = Int(token.dropFirst()) else { return nil }
            switch kind {
            case "m": return TitleID(type: .movie, id: id)
            case "t": return TitleID(type: .tv, id: id)
            default: return nil
            }
        }
        let bits = Array(parts[1])
        guard !deck.isEmpty, bits.count == deck.count else { return nil }
        let likes = Set(zip(deck, bits).filter { $0.1 == "1" }.map { $0.0 })
        return DuetInvite(deck: deck, likes: likes)
    }
}

enum DuetMatcher {
    /// Titles both people want, in deck order (the deck is already ranked by taste).
    static func matches(deck: [Title], first: Set<TitleID>, second: Set<TitleID>) -> [Title] {
        deck.filter { first.contains($0.id) && second.contains($0.id) }
    }

    /// When nothing matched: titles one person wanted, best rated first.
    static func closeCalls(deck: [Title], first: Set<TitleID>, second: Set<TitleID>) -> [Title] {
        deck.filter { first.contains($0.id) != second.contains($0.id) }
            .sorted { $0.voteAverage > $1.voteAverage }
    }
}

extension AppStore {
    /// Fifteen cards for a Watch Together round: personal picks mixed with what is trending and acclaimed.
    func duetDeck(type: MediaType?, size: Int = 15) async -> [Title] {
        if recommendations.isEmpty { await refresh() }
        let skip = seenOrHiddenIDs
        func fits(_ title: Title) -> Bool { (type == nil || title.type == type) && !skip.contains(title.id) }
        let personal = recommendations.map(\.title).filter(fits)
        let buzz = (trending + acclaimed).filter(fits)

        // Two personal picks, then one from the wider world, so both tastes get a chance.
        var deck: [Title] = []
        var used = Set<TitleID>()
        var p = personal.makeIterator(), b = buzz.makeIterator()
        var exhausted = false
        while deck.count < size && !exhausted {
            exhausted = true
            for next in [p.next(), p.next(), b.next()] {
                guard let title = next else { continue }
                exhausted = false
                if deck.count < size, used.insert(title.id).inserted { deck.append(title) }
            }
        }
        return deck
    }

    /// Loads the titles of an invite, in the same order as the sender saw them.
    func titles(for invite: DuetInvite) async -> [Title] {
        guard let tmdb else { return [] }
        let known = Dictionary((recommendations.map(\.title) + trending + acclaimed + watchlist).map { ($0.id, $0) },
                               uniquingKeysWith: { a, _ in a })
        let loaded = await withTaskGroup(of: (TitleID, Title?).self) { group in
            for id in invite.deck {
                group.addTask {
                    if let title = known[id] { return (id, title) }
                    return (id, try? await tmdb.title(for: id))
                }
            }
            var out: [TitleID: Title] = [:]
            for await (id, title) in group { out[id] = title }
            return out
        }
        return invite.deck.compactMap { loaded[$0] }
    }
}
