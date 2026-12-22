import Foundation

/// Facts about the app that the store listing and the About section share.
enum AppInfo {
    static let privacyURL = URL(string: "https://daga-p.github.io/Bijou-app/privacy.html")!
    static let supportURL = URL(string: "https://daga-p.github.io/Bijou-app/")!
    static let tmdbURL = URL(string: "https://www.themoviedb.org")!
    static let justWatchURL = URL(string: "https://www.justwatch.com")!
    static let traktURL = URL(string: "https://trakt.tv")!

    /// "1.1.0 (2)": the version people see in the App Store, then the build number.
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    /// The page on TMDB where a viewer review can be read in full and reported.
    static func reviewURL(id: String) -> URL? {
        URL(string: "https://www.themoviedb.org/review/\(id)")
    }
}
