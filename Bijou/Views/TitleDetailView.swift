import SwiftUI

struct TitleDetailView: View {
    @Environment(AppStore.self) private var store
    let title: Title
    @State private var detail: TitleDetail?
    @State private var ratings: ExternalRatings?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                ratingsRow
                actions
                if !title.overview.isEmpty {
                    Text(detail?.title.overview ?? title.overview)
                }
                if let watch = detail?.whereToWatch { whereToWatch(watch) }
                if let cast = detail?.cast, !cast.isEmpty { castRow(cast) }
                if let reviews = detail?.reviews, !reviews.isEmpty { reviewsSection(reviews) }
                if let error { Text(error).font(.footnote).foregroundStyle(.orange) }
                Text("Data from TMDB. Streaming availability from JustWatch.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(title.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            PosterView(url: title.posterURL(), width: 120)
            VStack(alignment: .leading, spacing: 6) {
                Text(title.name).font(.title2.bold())
                Text([title.type.label, title.year].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                if let d = detail {
                    if let seasons = d.seasons { Text("\(seasons) season\(seasons == 1 ? "" : "s")").font(.subheadline) }
                    if let minutes = d.runtimeMinutes, minutes > 0 { Text("\(minutes) min").font(.subheadline) }
                    Text(d.genres.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var ratingsRow: some View {
        HStack(spacing: 8) {
            if title.voteCount > 0 {
                RatingBadge(label: "TMDB", value: String(format: "%.1f", title.voteAverage), tint: .teal)
            }
            if let imdb = ratings?.imdb { RatingBadge(label: "IMDb", value: imdb, tint: .yellow) }
            if let rt = ratings?.rottenTomatoes { RatingBadge(label: "Rotten T.", value: rt, tint: .red) }
            if let mc = ratings?.metacritic { RatingBadge(label: "Metacritic", value: mc, tint: .green) }
        }
    }

    private var actions: some View {
        HStack {
            let seen = store.watchedIDs.contains(title.id)
            Button {
                seen ? store.removeWatched(title.id) : store.markWatched(title)
            } label: {
                Label(seen ? "Watched" : "Mark watched", systemImage: seen ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .buttonStyle(.bordered)
            Button {
                store.toggleFavorite(title)
            } label: {
                Label("Favourite", systemImage: store.isFavorite(title) ? "heart.fill" : "heart")
            }
            .buttonStyle(.bordered)
        }
    }

    private func whereToWatch(_ watch: WhereToWatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where to watch").font(.headline)
            if watch.stream.isEmpty {
                Text("Not on a subscription service in \(store.profile.region) right now.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(watch.stream) { provider in
                        let mine = store.profile.serviceIDs.contains(provider.id)
                        VStack(spacing: 4) {
                            AsyncImage(url: provider.logoURL) { $0.resizable() } placeholder: { Color(.tertiarySystemFill) }
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(mine ? Color.green : .clear, lineWidth: 3))
                            Text(mine ? "You have it" : provider.name).font(.caption2).lineLimit(1)
                        }
                        .frame(width: 72)
                    }
                }
            }
            if !watch.rent.isEmpty || !watch.buy.isEmpty {
                Text("Also to rent or buy on \(Set((watch.rent + watch.buy).map(\.name)).sorted().joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let link = watch.link { Link("All options", destination: link).font(.subheadline) }
        }
    }

    private func castRow(_ cast: [CastMember]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cast").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(cast) { member in
                        VStack(spacing: 4) {
                            AsyncImage(url: member.profilePath.flatMap { URL(string: "https://image.tmdb.org/t/p/w185\($0)") }) {
                                $0.resizable().scaledToFill()
                            } placeholder: { Color(.tertiarySystemFill) }
                                .frame(width: 64, height: 64).clipShape(Circle())
                            Text(member.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(width: 76)
                    }
                }
            }
        }
    }

    private func reviewsSection(_ reviews: [Review]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What viewers say").font(.headline)
            ForEach(reviews.prefix(5)) { review in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(review.author).font(.subheadline.bold())
                        if let rating = review.rating { Text("★ \(Int(rating))/10").font(.caption).foregroundStyle(.secondary) }
                    }
                    Text(review.content).font(.subheadline).lineLimit(6)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func load() async {
        guard let tmdb = store.tmdb else { return }
        do {
            let d = try await tmdb.detail(for: title.id, region: store.profile.region)
            detail = d
            if let imdbID = d.imdbID, let omdb = store.omdb {
                ratings = try? await omdb.ratings(imdbID: imdbID)
            }
        } catch {
            self.error = "Couldn't load details: \(error.localizedDescription)"
        }
    }
}
