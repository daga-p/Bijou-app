import Foundation
import WidgetKit

/// Keeps the home-screen widget in step with the picks on the home screen.
/// The widget cannot load anything itself, so the app saves the picks and their
/// posters in the folder the two share.
extension AppStore {
    /// The picks as the widget shows them. Pure, so it can be tested.
    nonisolated static func widgetPicks(from recommendations: [Recommendation],
                            platform: (Title) -> (name: String, mine: Bool)?,
                            posters: Set<String> = []) -> [WidgetPick] {
        recommendations.prefix(WidgetShared.pickCount).map { rec in
            let title = rec.title
            let spot = platform(title)
            let posterName = WidgetShared.posterName(type: title.type.rawValue, tmdbID: title.tmdbID)
            return WidgetPick(type: title.type.rawValue, tmdbID: title.tmdbID, name: title.name, year: title.year,
                              kind: title.type.label, match: MatchLabel.text(rec.matchPercent),
                              platform: spot?.name, onMyServices: spot?.mine ?? false,
                              reason: rec.reasons.first,
                              poster: posters.contains(posterName) ? posterName : nil)
        }
    }

    /// Saves the current picks for the widget and asks iOS to redraw it.
    /// Called after the home lists load and whenever the app goes to the background.
    func updateWidget() async {
        guard profile.onboarded, let folder = WidgetShared.folder else { return }
        let skip = seenOrHiddenIDs.union(watchlist.map(\.id))
        let top = Array(recommendations.filter { !skip.contains($0.id) }.prefix(WidgetShared.pickCount))
        // Nothing loaded yet (a cold start with no network): keep what the widget already has.
        guard !top.isEmpty else { return }
        await loadProviders(for: top.map(\.title))

        // Posters: download the ones that are missing, then drop the ones no longer shown.
        var wanted: [String: URL] = [:]
        for rec in top {
            if let url = rec.title.posterURL(width: 342) {
                wanted[WidgetShared.posterName(type: rec.title.type.rawValue, tmdbID: rec.title.tmdbID)] = url
            }
        }
        let missing = wanted.filter { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.key).path) }
        await withTaskGroup(of: Void.self) { group in
            for (name, url) in missing {
                let file = folder.appendingPathComponent(name)
                group.addTask {
                    guard let (data, response) = try? await URLSession.shared.data(from: url),
                          (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return }
                    try? data.write(to: file, options: .atomic)
                }
            }
        }
        let saved = Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("poster-") })
        for name in saved where wanted[name] == nil {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }

        let picks = Self.widgetPicks(from: top, platform: { self.platform(for: $0) }, posters: saved)
        // The same picks as last time: leave the widget alone, so it keeps its place in the rotation.
        if let old = WidgetShared.read(), old.picks == picks { return }
        if WidgetShared.write(WidgetSnapshot(updated: .now, picks: picks)) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetShared.kind)
        }
    }

    /// The title a widget tap asks for: one already on screen, or looked up on TMDB.
    func title(forWidgetLink url: URL) async -> Title? {
        guard let link = WidgetShared.parse(url), let type = MediaType(rawValue: link.type) else { return nil }
        let id = TitleID(type: type, id: link.tmdbID)
        if let known = recommendations.first(where: { $0.id == id })?.title
            ?? (trending + acclaimed + watchlist).first(where: { $0.id == id }) {
            return known
        }
        return try? await tmdb?.title(for: id)
    }
}
