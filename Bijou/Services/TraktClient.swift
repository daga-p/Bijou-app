import Foundation

/// Trakt (https://trakt.tv) keeps a log of what people watch, and many apps and
/// media players sync to it. We sign in with Trakt's device flow (the user types
/// a short code on Trakt's activate page), then read their watched movies and shows.
///
/// Only a Client ID is needed: Trakt no longer issues a Client Secret to new apps
/// and treats it as deprecated for user sign-in. Sign-in routes live on
/// auth.trakt.tv; everything else stays on api.trakt.tv.
/// Docs: https://developer.trakt.tv/docs/authentication-oauth
///
/// Note: since mid-2026, free Trakt accounts can connect only one third-party
/// app at a time; VIP accounts can connect more.
struct TraktClient {
    let clientID: String
    var session: URLSession = .shared
    private let base = URL(string: "https://api.trakt.tv")!
    private let authBase = URL(string: "https://auth.trakt.tv")!
    /// Must match the redirect URI registered for the Trakt app.
    static let redirectURI = "urn:ietf:wg:oauth:2.0:oob"

    static func fromBundle() -> TraktClient? {
        func value(_ key: String) -> String? {
            guard let v = Bundle.main.object(forInfoDictionaryKey: key) as? String,
                  !v.isEmpty, !v.hasPrefix("$(") else { return nil }
            return v
        }
        guard let id = value("TraktClientID") else { return nil }
        return TraktClient(clientID: id)
    }

    enum TraktError: LocalizedError, Equatable {
        case codeExpired, denied, alreadyUsed, invalidCode
        case accountLimit
        case unauthorized
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .codeExpired: "The code expired. Start again to get a new one."
            case .denied: "The connection was declined on Trakt."
            case .alreadyUsed: "That code was already used. Start again."
            case .invalidCode: "Trakt didn't recognise the code. Start again."
            case .accountLimit: "Your Trakt account has reached a limit. Free accounts can connect one app: disconnect another app in Trakt's settings, or upgrade to Trakt VIP."
            case .unauthorized: "Your Trakt sign-in has expired. Connect Trakt again."
            case .http(let code): "Trakt answered with status \(code)."
            }
        }
    }

    // MARK: Device sign-in

    struct DeviceCode: Decodable, Equatable {
        let deviceCode: String
        let userCode: String
        let verificationUrl: String
        let expiresIn: Int
        let interval: Int
    }

    enum PollResult: Equatable {
        case pending
        case slowDown
        case token(TraktToken)
    }

    func requestDeviceCode() async throws -> DeviceCode {
        let (data, status) = try await post("oauth/device/code", ["client_id": clientID])
        guard status == 200 else { throw Self.error(for: status) }
        return try Self.decoder.decode(DeviceCode.self, from: data)
    }

    /// Call every `interval` seconds until it returns a token or throws.
    func poll(_ code: DeviceCode) async throws -> PollResult {
        let (data, status) = try await post("oauth/device/token", [
            "code": code.deviceCode, "client_id": clientID,
        ])
        switch status {
        case 200: return .token(try Self.decodeToken(data))
        case 400: return .pending
        case 429: return .slowDown
        case 404: throw TraktError.invalidCode
        case 409: throw TraktError.alreadyUsed
        case 410: throw TraktError.codeExpired
        case 418: throw TraktError.denied
        default: throw Self.error(for: status)
        }
    }

    func refresh(_ token: TraktToken) async throws -> TraktToken {
        let (data, status) = try await post("oauth/token", [
            "refresh_token": token.refreshToken, "client_id": clientID,
            "redirect_uri": Self.redirectURI, "grant_type": "refresh_token",
        ])
        guard status == 200 else { throw status == 400 || status == 401 ? TraktError.unauthorized : Self.error(for: status) }
        return try Self.decodeToken(data)
    }

    func revoke(_ token: TraktToken) async {
        _ = try? await post("oauth/revoke", ["token": token.accessToken, "client_id": clientID])
    }

    // MARK: History

    struct WatchedItem: Decodable {
        struct Media: Decodable {
            struct IDs: Decodable { let trakt: Int?; let imdb: String?; let tmdb: Int? }
            let title: String
            let year: Int?
            let ids: IDs
        }
        let plays: Int?
        let lastWatchedAt: Date?
        let movie: Media?
        let show: Media?
    }

    /// Everything the user has watched. `type` is "movies" or "shows".
    func watched(_ type: String, token: TraktToken, maxPages: Int = 20) async throws -> [WatchedItem] {
        var all: [WatchedItem] = []
        var page = 1
        while page <= maxPages {
            var comps = URLComponents(url: base.appending(path: "sync/watched/\(type)"), resolvingAgainstBaseURL: false)!
            // extended=noseasons keeps show payloads small; page/limit for newer paginated responses.
            comps.queryItems = [.init(name: "extended", value: "noseasons"),
                                .init(name: "page", value: String(page)), .init(name: "limit", value: "250")]
            var req = URLRequest(url: comps.url!)
            applyHeaders(&req)
            req.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: req)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? -1
            guard status == 200 else { throw Self.error(for: status) }
            all += try Self.decoder.decode([WatchedItem].self, from: data)
            let pageCount = http?.value(forHTTPHeaderField: "X-Pagination-Page-Count").flatMap(Int.init) ?? 1
            if page >= pageCount { break }
            page += 1
        }
        return all
    }

    // MARK: Plumbing

    private func applyHeaders(_ req: inout URLRequest) {
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientID, forHTTPHeaderField: "trakt-api-key")
    }

    private func post(_ path: String, _ body: [String: String]) async throws -> (Data, Int) {
        // All OAuth routes (device code/token, refresh, revoke) are on auth.trakt.tv.
        var req = URLRequest(url: authBase.appending(path: path))
        req.httpMethod = "POST"
        applyHeaders(&req)
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? -1)
    }

    private static func error(for status: Int) -> TraktError {
        switch status {
        case 401, 403: .unauthorized
        case 420: .accountLimit
        default: .http(status)
        }
    }

    private struct TokenDTO: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresIn: Int
        let createdAt: Int?
    }

    private static func decodeToken(_ data: Data) throws -> TraktToken {
        let dto = try decoder.decode(TokenDTO.self, from: data)
        let created = dto.createdAt.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? .now
        return TraktToken(accessToken: dto.accessToken, refreshToken: dto.refreshToken,
                          expiresAt: created.addingTimeInterval(TimeInterval(dto.expiresIn)))
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: string) ?? ISO8601DateFormatter().date(from: string) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(string)"))
        }
        return d
    }()
}

struct TraktToken: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date

    var needsRefresh: Bool { expiresAt.timeIntervalSinceNow < 24 * 3600 }
}
