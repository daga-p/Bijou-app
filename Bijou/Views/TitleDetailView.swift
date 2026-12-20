import SwiftUI

struct TitleDetailView: View {
    @Environment(AppStore.self) private var store
    let title: Title
    @State private var detail: TitleDetail?
    @State private var ratings: ExternalRatings?
    @State private var error: String?

    @State private var pick: Recommendation?
    @State private var showAlertPrimer = false
    @AppStorage("hiddenReviewIDs") private var hiddenReviewIDs = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                VStack(alignment: .leading, spacing: 24) {
                    scores
                    if let pick, !pick.reasons.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Why Bijou picked it").font(.headline)
                            Text(pick.reasons.joined(separator: ". ") + ".")
                                .foregroundStyle(Velvet.muted)
                        }
                    }
                    if !title.overview.isEmpty {
                        Text(detail?.title.overview ?? title.overview)
                            .foregroundStyle(Velvet.muted)
                    }
                    if let watch = detail?.whereToWatch { whereToWatch(watch) }
                    if let cast = detail?.cast, !cast.isEmpty { castRow(cast) }
                    if let reviews = detail?.reviews, reviews.contains(where: { !hiddenReviews.contains($0.id) }) { reviewsSection(reviews) }
                    if let error { Text(error).font(.footnote).foregroundStyle(.orange) }
                    Text("Data from TMDB. Streaming availability from JustWatch.")
                        .font(.caption).foregroundStyle(Velvet.muted)
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Velvet.ground.ignoresSafeArea())
        .foregroundStyle(.white)
        .safeAreaInset(edge: .bottom) { rateBar }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if title.type == .tv {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await tapBell() }
                    } label: {
                        Image(systemName: store.isFollowing(title) ? "bell.fill" : "bell")
                    }
                    .sensoryFeedback(.selection, trigger: store.isFollowing(title))
                    .accessibilityLabel(store.isFollowing(title) ? "Stop new episode alerts" : "Alert me about new episodes")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.toggleWatchlist(title)
                } label: {
                    Image(systemName: store.isInWatchlist(title) ? "bookmark.fill" : "bookmark")
                }
                .accessibilityLabel(store.isInWatchlist(title) ? "Remove from Later" : "Save for later")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if store.hiddenIDs.contains(title.id) {
                        Button { store.unhide(title) } label: { Label("Show in my picks again", systemImage: "eye") }
                    } else {
                        Button { store.hide(title) } label: { Label("Not interested (hide)", systemImage: "eye.slash") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .alert("New episode alerts", isPresented: $showAlertPrimer) {
            Button("Turn on alerts") {
                Task {
                    _ = await EpisodeAlerts.requestPermission()
                    store.toggleFollow(title)
                }
            }
            Button("Follow without alerts") { store.toggleFollow(title) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Bijou can tell you on the day a new season or episode of \(title.name) comes out. Nothing else, ever.")
        }
        .task {
            if pick == nil { pick = store.recommendations.first { $0.id == title.id } }
            await load()
        }
    }

    /// The bell: explain first, then let iOS ask for permission, and only the first time.
    private func tapBell() async {
        if !store.isFollowing(title), await EpisodeAlerts.status() == .notDetermined {
            showAlertPrimer = true
        } else {
            store.toggleFollow(title)
        }
    }

    private var metaLine: String {
        var parts = [title.type.label]
        if let year = title.year { parts.append(year) }
        if let seasons = detail?.seasons { parts.append("\(seasons) season\(seasons == 1 ? "" : "s")") }
        if let minutes = detail?.runtimeMinutes, minutes > 0 { parts.append("\(minutes) min") }
        if let genres = detail?.genres, !genres.isEmpty { parts.append(genres.prefix(2).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    private var hero: some View {
        Velvet.surface
            .frame(maxWidth: .infinity)
            .frame(height: 380)
            .overlay {
                AsyncImage(url: title.posterURL(width: 780) ?? title.backdropURL()) {
                    $0.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
            .overlay {
                LinearGradient(colors: [.clear, Velvet.ground], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title.name)
                        .font(Velvet.display(.largeTitle, weight: .semibold))
                        .lineLimit(3)
                    Text(metaLine).font(.subheadline).foregroundStyle(Velvet.muted)
                }
                .padding(.horizontal, 24)
            }
            .clipped()
    }

    private struct Score: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    private var scoreItems: [Score] {
        var items: [Score] = []
        if let imdb = ratings?.imdb { items.append(Score(label: "IMDb", value: imdb)) }
        if let rt = ratings?.rottenTomatoes { items.append(Score(label: "Critics", value: rt)) }
        if items.count < 2, let mc = ratings?.metacritic { items.append(Score(label: "Metacritic", value: mc)) }
        if items.count < 2, title.voteCount > 0 {
            items.append(Score(label: "TMDB", value: String(format: "%.1f", title.voteAverage)))
        }
        if let pick { items.append(Score(label: "Your match", value: MatchLabel.short(pick.matchPercent))) }
        return items
    }

    private var scores: some View {
        HStack(spacing: 10) {
            ForEach(scoreItems) { item in
                VStack(spacing: 2) {
                    Text(item.value).font(.title3.bold().monospacedDigit())
                    Text(item.label).font(.caption).foregroundStyle(Velvet.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Floating bar: mark as seen, thumbs down, thumbs up.
    private var rateBar: some View {
        let seen = store.watchedIDs.contains(title.id)
        return HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) { store.toggleSeen(title) }
            } label: {
                Label(seen ? "Seen" : "Mark as seen", systemImage: "checkmark")
                    .font(.headline)
                    .foregroundStyle(seen ? Color.white : BijouColor.night)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(seen ? Velvet.surface2 : Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: seen)
            .accessibilityAddTraits(seen ? .isSelected : [])
            ThumbButton(title: title, rating: .down, circle: 52)
            ThumbButton(title: title, rating: .up, circle: 52)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Velvet.line))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func whereToWatch(_ watch: WhereToWatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where to watch").font(.headline)
            if watch.stream.isEmpty {
                Text("Not on a subscription service in \(store.profile.region) right now.")
                    .font(.subheadline).foregroundStyle(Velvet.muted)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(watch.stream) { provider in
                        let mine = store.profile.serviceIDs.contains(provider.id)
                        VStack(spacing: 4) {
                            AsyncImage(url: provider.logoURL) { $0.resizable() } placeholder: { Velvet.surface2 }
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(mine ? Velvet.pink : .clear, lineWidth: 3))
                            Text(mine ? "In your plan" : provider.name).font(.caption).lineLimit(1)
                        }
                        .frame(width: 72)
                    }
                }
            }
            if !watch.rent.isEmpty || !watch.buy.isEmpty {
                Text("Also to rent or buy on \(Set((watch.rent + watch.buy).map(\.name)).sorted().joined(separator: ", "))")
                    .font(.caption).foregroundStyle(Velvet.muted)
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
                            } placeholder: { Velvet.surface2 }
                                .frame(width: 64, height: 64).clipShape(Circle())
                            Text(member.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(width: 76)
                    }
                }
            }
        }
    }

    /// Ids of reviews this person chose to hide, kept between launches.
    private var hiddenReviews: Set<String> {
        Set(hiddenReviewIDs.split(separator: ",").map(String.init))
    }

    private func hide(_ review: Review) {
        hiddenReviewIDs = (hiddenReviews.union([review.id])).sorted().joined(separator: ",")
    }

    private func reviewsSection(_ reviews: [Review]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What viewers say").font(.headline)
            Text("Written by TMDB members. They are not Bijou's views.")
                .font(.caption).foregroundStyle(Velvet.muted)
            ForEach(reviews.filter { !hiddenReviews.contains($0.id) }.prefix(5)) { review in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(review.author).font(.subheadline.bold())
                        if let rating = review.rating { Text("★ \(Int(rating))/10").font(.caption).foregroundStyle(Velvet.muted) }
                        Spacer()
                        // Reviews are written by TMDB members, so anyone can hide one or report it there.
                        Menu {
                            Button("Hide this review", systemImage: "eye.slash") { hide(review) }
                            if let url = AppInfo.reviewURL(id: review.id) {
                                Link(destination: url) { Label("Report on TMDB", systemImage: "flag") }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .frame(width: 32, height: 24)
                                .contentShape(Rectangle())
                        }
                        .foregroundStyle(Velvet.muted)
                        .accessibilityLabel("Review options")
                    }
                    Text(review.content).font(.subheadline).foregroundStyle(Velvet.muted).lineLimit(6)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
