import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Uses Apple's on-device language model, where the iPhone has one, to understand
/// a request better than the rules can. It is free, private and works offline.
/// On other iPhones this returns nil and Ask Bijou uses the rules alone.
enum OnDeviceAsk {
    static func understand(_ text: String, rules: AskQuery) async -> AskQuery? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            return await OnDeviceModel.understand(text, rules: rules)
        }
        #endif
        return nil
    }

    /// Fills the gaps in what the rules found with what the model found.
    /// The rules win where both have an answer, because they never invent things.
    static func merge(rules: AskQuery, kind: String, genres: [String], maxMinutes: Int,
                      fromYear: Int, toYear: Int, similarTo: String, person: String) -> AskQuery {
        var query = rules
        if query.type == nil {
            switch kind.lowercased() {
            case "movie", "film": query.type = .movie
            case "series", "show", "tv": query.type = .tv
            default: break
            }
        }
        if query.genreKeys.isEmpty {
            let wanted = genres.map { $0.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "") }
            query.genreKeys = GenreOption.all.map(\.id).filter { wanted.contains($0) }
        }
        if query.maxRuntime == nil, (20...400).contains(maxMinutes) { query.maxRuntime = maxMinutes }
        if query.minYear == nil, query.maxYear == nil {
            if (1900...2100).contains(fromYear) { query.minYear = fromYear }
            if (1900...2100).contains(toYear) { query.maxYear = toYear }
        }
        let title = similarTo.trimmingCharacters(in: .whitespaces)
        if query.similarTo == nil, title.count > 1 { query.similarTo = title }
        let name = person.trimmingCharacters(in: .whitespaces)
        if query.person == nil, name.contains(" ") { query.person = name }
        return query
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable(description: "What a person wants to watch")
struct AskIntent {
    @Guide(description: "One of: movie, series, any")
    var kind: String

    @Guide(description: "Genres named or implied, only from: action, adventure, animation, comedy, crime, documentary, drama, family, fantasy, history, horror, mystery, romance, scifi, thriller, war, western, reality. Empty if none.")
    var genres: [String]

    @Guide(description: "Longest running time in minutes, or 0 if not mentioned")
    var maxMinutes: Int

    @Guide(description: "Earliest release year, or 0 if not mentioned")
    var fromYear: Int

    @Guide(description: "Latest release year, or 0 if not mentioned")
    var toYear: Int

    @Guide(description: "The title of a movie or series they want something similar to, or empty")
    var similarTo: String

    @Guide(description: "The full name of an actor or director they mentioned, or empty")
    var person: String
}

@available(iOS 26.0, *)
enum OnDeviceModel {
    static func understand(_ text: String, rules: AskQuery) async -> AskQuery? {
        guard SystemLanguageModel.default.isAvailable else { return nil }
        let session = LanguageModelSession(
            instructions: "You read a short request for something to watch and extract what was asked. Never add anything the person did not say."
        )
        guard let response = try? await session.respond(to: text, generating: AskIntent.self) else { return nil }
        let intent = response.content
        let merged = OnDeviceAsk.merge(rules: rules, kind: intent.kind, genres: intent.genres,
                                       maxMinutes: intent.maxMinutes, fromYear: intent.fromYear,
                                       toYear: intent.toYear, similarTo: intent.similarTo, person: intent.person)
        return merged == rules ? nil : merged
    }
}
#endif
