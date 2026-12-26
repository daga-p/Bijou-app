import SwiftUI
import UIKit

/// Home: tonight's picks first, then what's trending and a short list of more picks.
struct HomeView: View {
    @Environment(AppStore.self) private var store
    /// Opens the Top 100 tab on movies or series.
    var onTop100: (MediaType) -> Void = { _ in }
    @State private var filter: MediaType? = nil
    @State private var trendingTab = TrendingTab.acclaimed
    @State private var showPrism = false
    @State private var showAllMore = false
    @State private var showSearch = false

    enum TrendingTab: String, CaseIterable, Identifiable {
        case acclaimed = "New and acclaimed"
        case buzzing = "Buzzing this week"
        var id: String { rawValue }
    }

    private var picks: [Recommendation] {
        store.recommendations.filter { filter == nil || $0.title.type == filter }
    }

    private var trendingTitles: [Title] {
        let all = trendingTab == .acclaimed ? store.acclaimed : store.trending
        return Array(all.filter { filter == nil || $0.type == filter }.prefix(15))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    typeSwitch
                    if let error = store.lastError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 24)
                    }
                    pickSection
                    PrismCard { showPrism = true }
                        .padding(.horizontal, 24)
                    if !store.acclaimed.isEmpty || !store.trending.isEmpty { trendingSection }
                    Top100Shortcut(open: onTop100)
                        .padding(.horizontal, 24)
                    if picks.count > 5 { moreSection }
                    Text("Data from TMDB.")
                        .font(.caption)
                        .foregroundStyle(Velvet.muted)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Velvet.ground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .sheet(isPresented: $showPrism) { PrismView() }
            .sheet(isPresented: $showSearch) { SearchView() }
            .refreshable { await store.refresh() }
            .task { if store.recommendations.isEmpty { await store.refresh() } }
        }
    }

    private var header: some View {
        HStack {
            BijouLogo(size: 22).foregroundStyle(.white)
            Spacer()
            Text(Date.now.formatted(.dateTime.weekday(.wide)))
                .font(.subheadline)
                .foregroundStyle(Velvet.muted)
            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .accessibilityLabel("Search")
            SettingsButton()
        }
        .padding(.leading, 24)
        .padding(.trailing, 12)
    }

    /// Series / Movies / All. Applies to everything on the page.
    private var typeSwitch: some View {
        HStack(spacing: 4) {
            typeButton("All", nil)
            typeButton("Series", .tv)
            typeButton("Movies", .movie)
        }
        .padding(4)
        .background(Velvet.surface, in: Capsule())
        .padding(.horizontal, 24)
    }

    private func typeButton(_ label: String, _ type: MediaType?) -> some View {
        let on = filter == type
        return Button {
            withAnimation(.snappy) { filter = type }
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? BijouColor.night : Color.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Color.white : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Trending

    private var trendingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "flame").foregroundStyle(Velvet.pink).accessibilityHidden(true)
                SectionTitle(text: "Trending now")
            }
            .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TrendingTab.allCases) { tab in
                        Button {
                            trendingTab = tab
                        } label: {
                            Text(tab.rawValue)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(trendingTab == tab ? BijouColor.night : Color.white)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(trendingTab == tab ? Color.white : Velvet.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(trendingTab == tab ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 24)
            }

            if trendingTitles.isEmpty {
                Text("Nothing here right now. Pull down to refresh.")
                    .font(.footnote)
                    .foregroundStyle(Velvet.muted)
                    .padding(.horizontal, 24)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(Array(trendingTitles.enumerated()), id: \.element.id) { index, title in
                            NavigationLink(value: title) {
                                TrendingCard(rank: index + 1, title: title)
                            }
                            .buttonStyle(.plain)
                            .quickActions(for: title)
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }
        }
    }

    // MARK: Tonight's pick

    private var pickSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Tonight's picks for you")
                .padding(.horizontal, 24)

            if picks.isEmpty {
                if store.isLoading && store.recommendations.isEmpty {
                    PickSkeleton().padding(.horizontal, 24)
                } else if !store.isLoading {
                    Text(store.filtersToMyServices
                         ? "Nothing new on your services right now. Pull down to refresh, or turn off \"Only show titles on my services\" in Settings."
                         : "You're all caught up. Pull down to refresh your picks.")
                        .font(.subheadline)
                        .foregroundStyle(Velvet.muted)
                        .padding(.horizontal, 24)
                }
            } else {
                // Swipe sideways through the top five. Acting on one brings in the next.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(picks.prefix(5))) { pick in
                            VStack(spacing: 14) {
                                NavigationLink(value: pick.title) {
                                    HeroCard(rec: pick)
                                }
                                .buttonStyle(.plain)
                                .quickActions(for: pick.title)
                                pickActions(pick.title)
                            }
                            .containerRelativeFrame(.horizontal) { length, _ in length * 0.9 }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 24, for: .scrollContent)
            }
        }
    }

    /// Four one-tap actions per pick. After Seen or Loved it, the bar at the
    /// bottom offers both thumbs and Undo.
    private func pickActions(_ title: Title) -> some View {
        HStack(alignment: .top) {
            RoundAction(icon: "bookmark", label: "Later") {
                tapFeedback()
                withAnimation(.snappy) { store.toggleWatchlist(title) }
            }
            .frame(maxWidth: .infinity)
            RoundAction(icon: "eye.slash", label: "Not for me") {
                tapFeedback()
                withAnimation(.snappy) { store.hide(title) }
            }
            .frame(maxWidth: .infinity)
            RoundAction(icon: "checkmark", label: "Seen") {
                tapFeedback()
                withAnimation(.snappy) { store.markWatched(title) }
            }
            .frame(maxWidth: .infinity)
            RoundAction(icon: "hand.thumbsup", label: "Loved it") {
                tapFeedback()
                withAnimation(.snappy) { store.rate(title, .up) }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @MainActor private func tapFeedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "More for you")
            LazyVStack(spacing: 12) {
                ForEach(Array(picks.dropFirst(5).prefix(showAllMore ? 40 : 6))) { rec in
                    PickRow(rec: rec)
                }
            }
            if !showAllMore && picks.count > 11 {
                Button("Show more") {
                    withAnimation(.snappy) { showAllMore = true }
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(.horizontal, 24)
    }
}

/// Grey shapes in the layout of a pick, shown while the first picks load.
private struct PickSkeleton: View {
    @State private var dim = false

    var body: some View {
        VStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Velvet.surface)
                .frame(height: 230)
            HStack(spacing: 10) {
                Capsule().fill(Velvet.surface).frame(height: 48)
                Capsule().fill(Velvet.surface).frame(height: 48)
            }
        }
        .opacity(dim ? 0.5 : 1)
        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
        .onAppear { dim = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Finding picks")
    }
}

/// Poster with its place in the chart and the audience score.
private struct TrendingCard: View {
    @Environment(AppStore.self) private var store
    let rank: Int
    let title: Title

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PosterView(url: title.posterURL(width: 342), width: 112, radius: 14)
                .overlay(alignment: .topLeading) {
                    Text("\(rank)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 26, minHeight: 26)
                        .background(Velvet.ground, in: Circle())
                        .padding(8)
                }
                .overlay(alignment: .bottomTrailing) {
                    if store.watchedIDs.contains(title.id) {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(BijouColor.night)
                            .frame(width: 26, height: 26)
                            .background(Velvet.pink, in: Circle())
                            .padding(8)
                            .accessibilityLabel("Seen")
                    }
                }
            if title.voteCount > 0 {
                Label(String(format: "%.1f", title.voteAverage), systemImage: "star.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Velvet.muted)
            }
            PlatformTag(title: title)
        }
        .frame(width: 112, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Number \(rank), \(title.name)")
    }
}

/// The big card for tonight's pick.
private struct HeroCard: View {
    let rec: Recommendation

    private var meta: String {
        var parts = [rec.title.type.label]
        if let year = rec.title.year { parts.append(year) }
        if rec.title.voteCount > 0 { parts.append(String(format: "★ %.1f", rec.title.voteAverage)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Velvet.surface
            .frame(maxWidth: .infinity)
            .frame(height: 230)
            .overlay {
                AsyncImage(url: rec.title.backdropURL() ?? rec.title.posterURL(width: 500)) {
                    $0.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
            .overlay {
                LinearGradient(colors: [.clear, Velvet.ground.opacity(0.92)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .topLeading) {
                Text(MatchLabel.text(rec.matchPercent))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Velvet.ground, in: Capsule())
                    .padding(14)
            }
            .overlay(alignment: .topTrailing) {
                PlatformTag(title: rec.title).padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(rec.title.name)
                        .font(Velvet.display(.title, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(meta).font(.footnote).foregroundStyle(.white)
                    if let reason = rec.reasons.first {
                        Text(reason).font(.footnote).foregroundStyle(BijouColor.blush)
                    }
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// A pick in the list, with Seen and thumbs right on the row.
private struct PickRow: View {
    let rec: Recommendation

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            NavigationLink(value: rec.title) {
                PosterView(url: rec.title.posterURL(width: 185), width: 84)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                NavigationLink(value: rec.title) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rec.title.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                        Text("\(MatchLabel.text(rec.matchPercent)) · \(rec.title.type.label)")
                            .font(.caption).foregroundStyle(Velvet.muted)
                        if let reason = rec.reasons.first {
                            Text(reason).font(.caption).foregroundStyle(BijouColor.blush).lineLimit(1)
                        }
                        PlatformTag(title: rec.title)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    SeenPill(title: rec.title)
                    ThumbButton(title: rec.title, rating: .down, circle: 44)
                    ThumbButton(title: rec.title, rating: .up, circle: 44)
                }
            }
            .frame(minHeight: 126)
        }
        .padding(12)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .quickActions(for: rec.title)
    }
}

struct SearchView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Title] = []

    var body: some View {
        NavigationStack {
            List(results) { title in
                NavigationLink(value: title) { TitleRow(title: title) }
                    .listRowBackground(Color.clear)
                    .quickActions(for: title)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Velvet.ground.ignoresSafeArea())
            .overlay {
                if query.isEmpty { ContentUnavailableView("Search movies and series", systemImage: "magnifyingglass") }
            }
            .navigationTitle("Search")
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .searchable(text: $query, prompt: "Title")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task(id: query) {
                guard query.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                results = (try? await store.tmdb?.searchMulti(query)) ?? []
            }
        }
    }
}
