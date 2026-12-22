import Foundation

/// One pick as the home-screen widget shows it. Plain text only, so the widget
/// needs none of the app's own types.
struct WidgetPick: Codable, Hashable, Identifiable {
    /// "movie" or "tv", as in `MediaType`.
    let type: String
    let tmdbID: Int
    let name: String
    let year: String?
    /// "Movie" or "Series".
    let kind: String
    /// "Great match", "Good match" or "Worth a look".
    let match: String
    /// Where it streams ("Netflix"), if known.
    let platform: String?
    /// True when `platform` is one of the services the user pays for.
    let onMyServices: Bool
    /// "Because you liked Severance".
    let reason: String?
    /// File name of the poster saved next to the snapshot, if it was downloaded.
    let poster: String?

    var id: String { "\(type)-\(tmdbID)" }

    /// "2024 · Series"
    var meta: String {
        [year, kind].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// What the app hands to the widget: the current picks, best first.
struct WidgetSnapshot: Codable, Equatable {
    var updated: Date
    var picks: [WidgetPick]
}

/// The folder the app and its widget share, and the links the widget opens.
/// The app writes here; the widget only reads.
enum WidgetShared {
    /// Must match the App Group in project.yml (both targets).
    static let appGroup = "group.io.github.daga-p.bijou"
    /// The widget's name inside WidgetKit.
    static let kind = "BijouPicks"
    static let scheme = "bijou"
    static let titleHost = "title"
    /// How many picks the widget rotates through.
    static let pickCount = 6

    /// Nil when the App Group is not set up (for example an unsigned test build).
    static var folder: URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else { return nil }
        let folder = base.appendingPathComponent("widget", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static let snapshotName = "picks.json"

    static func read() -> WidgetSnapshot? {
        guard let folder,
              let data = try? Data(contentsOf: folder.appendingPathComponent(snapshotName)) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    @discardableResult
    static func write(_ snapshot: WidgetSnapshot) -> Bool {
        guard let folder, let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? data.write(to: folder.appendingPathComponent(snapshotName), options: .atomic)) != nil
    }

    static func posterName(type: String, tmdbID: Int) -> String { "poster-\(type)-\(tmdbID).jpg" }

    static func posterURL(named name: String) -> URL? { folder?.appendingPathComponent(name) }

    /// bijou://title?type=tv&id=123: opens that title in the app.
    static func link(type: String, tmdbID: Int) -> URL {
        URL(string: "\(scheme)://\(titleHost)?type=\(type)&id=\(tmdbID)") ?? URL(string: "\(scheme)://\(titleHost)")!
    }

    static func link(for pick: WidgetPick) -> URL { link(type: pick.type, tmdbID: pick.tmdbID) }

    /// Reads a link made by `link(type:tmdbID:)`. Nil for any other link.
    static func parse(_ url: URL) -> (type: String, tmdbID: Int)? {
        guard url.scheme == scheme, url.host == titleHost,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let type = items.first(where: { $0.name == "type" })?.value, type == "movie" || type == "tv",
              let raw = items.first(where: { $0.name == "id" })?.value, let id = Int(raw), id > 0 else { return nil }
        return (type, id)
    }

    /// The picks a widget shows at one moment: the list turned so that a different
    /// pick leads each time. `step` counts the turns since the list was made.
    static func rotated(_ picks: [WidgetPick], step: Int) -> [WidgetPick] {
        guard picks.count > 1 else { return picks }
        let start = ((step % picks.count) + picks.count) % picks.count
        return Array(picks[start...] + picks[..<start])
    }
}
