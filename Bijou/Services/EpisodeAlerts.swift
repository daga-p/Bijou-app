import Foundation
import UserNotifications

/// Local alerts for new episodes and seasons of series the user follows.
/// Everything is scheduled on the phone, so there is no server to run.
enum EpisodeAlerts {
    static let idPrefix = "bijou.episode."
    /// Matches BGTaskSchedulerPermittedIdentifiers in project.yml.
    static let refreshTaskID = (Bundle.main.bundleIdentifier ?? "io.github.daga-p.bijou") + ".refresh"

    /// The words of an alert. Pure, so it can be tested.
    static func text(for episode: UpcomingEpisode) -> (title: String, body: String) {
        if episode.isSeasonStart {
            let what = episode.season <= 1 ? "\(episode.show.name) starts today" : "Season \(episode.season) of \(episode.show.name) starts today"
            return ("New season", what)
        }
        var body = "Season \(episode.season), episode \(episode.episode) is out today"
        if let name = episode.name, !name.isEmpty, !name.lowercased().hasPrefix("episode") { body += ": \(name)" }
        return (episode.show.name, body)
    }

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Shows the system permission prompt. Call it only after the user tapped a bell.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every scheduled alert with one per upcoming episode, at 9 in the morning of its air date.
    static func schedule(_ upcoming: [UpcomingEpisode]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let granted: Set<UNAuthorizationStatus> = [.authorized, .provisional]
        let current = await status()
        guard granted.contains(current) else { return }

        for episode in upcoming.prefix(40) {
            var when = Calendar.current.dateComponents([.year, .month, .day], from: episode.airDate)
            when.hour = 9
            guard let fire = Calendar.current.date(from: when), fire > .now else { continue }
            let words = text(for: episode)
            let content = UNMutableNotificationContent()
            content.title = words.title
            content.body = words.body
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            let id = "\(idPrefix)\(episode.show.tmdbID).\(episode.season).\(episode.episode)"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}

extension AppStore {
    func isFollowing(_ title: Title) -> Bool { following.contains { $0.id == title.id } }

    func toggleFollow(_ title: Title) {
        guard title.type == .tv else { return }
        if let i = following.firstIndex(where: { $0.id == title.id }) {
            following.remove(at: i)
            upcoming.removeAll { $0.id == title.id }
        } else {
            following.insert(title, at: 0)
        }
        save()
        Task { await refreshUpcoming() }
    }

    /// Series the user loved but does not follow yet, offered in Library.
    var lovedSeriesNotFollowed: [Title] {
        watched.filter { $0.rating == .up && $0.title.type == .tv && !isFollowing($0.title) }.map(\.title)
    }

    /// Looks up the next episode of every followed series and reschedules the alerts.
    func refreshUpcoming() async {
        guard let tmdb, !following.isEmpty else {
            if !upcoming.isEmpty { upcoming = []; save() }
            await EpisodeAlerts.schedule([])
            return
        }
        let shows = Array(following.prefix(60))
        let found = await withTaskGroup(of: UpcomingEpisode?.self) { group in
            for show in shows {
                group.addTask { try? await tmdb.nextEpisode(for: show) }
            }
            var out: [UpcomingEpisode] = []
            for await episode in group { if let episode { out.append(episode) } }
            return out
        }
        let today = Calendar.current.startOfDay(for: .now)
        upcoming = found.filter { $0.airDate >= today }.sorted { $0.airDate < $1.airDate }
        save()
        await EpisodeAlerts.schedule(upcoming)
    }
}
