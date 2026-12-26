import SwiftUI

/// Top 100: the best-rated movies and series, overall and per genre.
/// The ranking is the same for everyone; the one-tap actions are the person's own.
struct Top100View: View {
    @Environment(AppStore.self) private var store
    /// Movies or series. Owned by the tab bar, so the home screen can open either one.
    @Binding var type: MediaType

    @State private var genreID: Int? = nil
    @State private var onlyMine = false
    @State private var hideSeen = false
    @State private var titles: [Title] = []
    @State private var isLoading = false
    @State private var failed = false
    /// The list now on screen, so coming back from a title page does not load it again.
    @State private var loadedKey: String?
    @State private var retries = 0

    private var list: TopList {
        TopList.lists(for: type).first { $0.genreID == genreID } ?? .overall(type)
    }

    private var hasServices: Bool { !store.profile.serviceIDs.isEmpty }

    private var serviceIDs: Set<Int> {
        onlyMine && hasServices ? store.profile.serviceIDs : []
    }

    private var cacheKey: String {
        list.cacheKey(taste: store.taste, serviceIDs: serviceIDs, region: store.profile.region)
    }

    /// Rank and title, minus seen titles when "Hide seen" is on. Ranks keep their real number.
    private var rows: [RankedTitle] {
        let seen = store.watchedIDs
        return titles.enumerated().compactMap { index, title in
            hideSeen && seen.contains(title.id) ? nil : RankedTitle(rank: index + 1, title: title)
        }
    }

    private var seenCount: Int {
        let seen = store.watchedIDs
        return titles.filter { seen.contains($0.id) }.count
    }

    private var heading: String {
        let short = !isLoading && !titles.isEmpty && titles.count < TopList.size
        return list.heading(count: short ? titles.count : TopList.size)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Text("Top 100").font(Velvet.display(.largeTitle))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 24)
                    typeSwitch
                    genreChips
                    listHeader
                    content
                    Text("Ranked by TMDB audience ratings. Data from TMDB.")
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
            .refreshable { await load(force: true) }
            .task(id: "\(cacheKey)#\(retries)") { await load() }
            .onChange(of: type) { genreID = nil }
        }
    }

    // MARK: Controls

    private var typeSwitch: some View {
        HStack(spacing: 4) {
            typeButton("Movies", .movie)
            typeButton("Series", .tv)
        }
        .padding(4)
        .background(Velvet.surface, in: Capsule())
        .padding(.horizontal, 24)
    }

    private func typeButton(_ label: String, _ value: MediaType) -> some View {
        let on = type == value
        return Button {
            withAnimation(.snappy) { type = value }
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

    private var genreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TopList.lists(for: type)) { option in
                    let on = option.genreID == genreID
                    Button {
                        genreID = option.genreID
                    } label: {
                        Text(option.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? BijouColor.night : Color.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(on ? Color.white : Velvet.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: heading)
            if !titles.isEmpty {
                Text("You have seen \(seenCount) of \(titles.count)" + (serviceIDs.isEmpty ? "" : " on your services"))
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
            }
            HStack(spacing: 8) {
                if hasServices {
                    Chip(label: "On my services", selected: onlyMine) { onlyMine.toggle() }
                }
                Chip(label: "Hide seen", selected: hideSeen) {
                    withAnimation(.snappy) { hideSeen.toggle() }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
    }

    // MARK: The list

    @ViewBuilder private var content: some View {
        if titles.isEmpty {
            if failed {
                VStack(alignment: .leading, spacing: 12) {
                    Text("This list could not be loaded. Check your connection and try again.")
                        .font(.subheadline)
                        .foregroundStyle(Velvet.muted)
                    Button("Try again") { retries += 1 }
                        .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.horizontal, 24)
            } else if isLoading || loadedKey != cacheKey {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Text(serviceIDs.isEmpty
                     ? "There is nothing to rank here yet."
                     : "Nothing in this list is on your services right now. Turn off \"On my services\" to see the full list.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
                    .padding(.horizontal, 24)
            }
        } else if rows.isEmpty {
            Text("You have seen every title on this list.")
                .font(.subheadline)
                .foregroundStyle(Velvet.muted)
                .padding(.horizontal, 24)
        } else {
            ForEach(rows) { row in
                Top100Row(rank: row.rank, title: row.title)
                    .padding(.horizontal, 16)
            }
            if isLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    // MARK: Loading

    /// Shows the saved copy when it is less than a day old. Otherwise loads the list
    /// page by page, showing titles as they arrive.
    @MainActor private func load(force: Bool = false) async {
        guard let tmdb = store.tmdb else { return }
        let list = self.list
        let taste = store.taste
        let services = serviceIDs
        let region = store.profile.region
        let key = list.cacheKey(taste: taste, serviceIDs: services, region: region)

        if !force {
            if loadedKey == key && !titles.isEmpty { return }
            if let saved = TopListCache.load(key), TopListCache.isFresh(saved) {
                titles = saved.titles
                loadedKey = key
                failed = false
                isLoading = false
                return
            }
            titles = []
        }
        isLoading = true
        failed = false

        var found: [Title] = []
        var have: Set<TitleID> = []
        var complete = true
        for page in 1...TopList.maxPages where found.count < TopList.size {
            do {
                let filter = list.filter(taste: taste, serviceIDs: services, region: region, page: page)
                let batch = try await tmdb.discover(list.type, filter: filter)
                if Task.isCancelled { return }
                if batch.isEmpty { break }
                for title in batch where list.keeps(title, taste: taste) && have.insert(title.id).inserted {
                    found.append(title)
                }
                found = Array(found.prefix(TopList.size))
                if !force { titles = found }
            } catch {
                if Task.isCancelled { return }
                complete = false
                break
            }
        }

        if complete {
            titles = found
            loadedKey = key
            TopListCache.save(found, key: key)
        } else if titles.isEmpty {
            // No connection: yesterday's list is better than none.
            if let saved = TopListCache.load(key) {
                titles = saved.titles
                loadedKey = key
            } else {
                failed = true
            }
        }
        isLoading = false
    }
}

private struct RankedTitle: Identifiable {
    let rank: Int
    let title: Title
    var id: TitleID { title.id }
}

/// One ranked title, with Seen, Later and both thumbs on the row.
private struct Top100Row: View {
    @Environment(AppStore.self) private var store
    let rank: Int
    let title: Title

    var body: some View {
        // Thumbs down on an unseen title hides it from the picks. Here it stays, dimmed,
        // so the ranking has no holes.
        let hidden = store.hiddenIDs.contains(title.id)
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: title) {
                HStack(alignment: .top, spacing: 12) {
                    Text("\(rank)")
                        .font(Velvet.display(.title2))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(rank <= 3 ? Velvet.pink : Color.white)
                        .frame(width: 40, alignment: .leading)
                    PosterView(url: title.posterURL(width: 185), width: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            if let year = title.year { Text(year) }
                            Label(String(format: "%.1f", title.voteAverage), systemImage: "star.fill")
                                .labelStyle(.titleAndIcon)
                        }
                        .font(.caption)
                        .foregroundStyle(Velvet.muted)
                        PlatformTag(title: title)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hidden ? 0.5 : 1)
            .accessibilityLabel("Number \(rank), \(title.name)")

            HStack(spacing: 8) {
                SeenPill(title: title)
                LaterPill(title: title)
                Spacer(minLength: 0)
                ThumbButton(title: title, rating: .down, circle: 44)
                ThumbButton(title: title, rating: .up, circle: 44)
            }
        }
        .padding(12)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .quickActions(for: title)
    }
}

/// The Top 100 entry on the home screen: two buttons that open the tab on movies or series.
struct Top100Shortcut: View {
    let open: (MediaType) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "trophy").foregroundStyle(Velvet.pink).accessibilityHidden(true)
                SectionTitle(text: "Top 100")
            }
            HStack(spacing: 10) {
                button("Movies", .movie)
                button("Series", .tv)
            }
        }
    }

    private func button(_ label: String, _ type: MediaType) -> some View {
        Button {
            open(type)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.headline).foregroundStyle(.white)
                    Text("The 100 best rated").font(.caption).foregroundStyle(Velvet.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Velvet.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Top 100 \(label.lowercased())")
    }
}
