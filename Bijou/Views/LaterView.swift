import SwiftUI

/// Later: everything the user saved, built to help them actually watch it.
/// Shows where each title streams, lets them narrow the list, and picks one for tonight.
struct LaterView: View {
    @Environment(AppStore.self) private var store
    /// Called from the empty state, to send the user back to their picks.
    @Binding var part: LibraryPart
    var onBrowse: () -> Void = {}

    @State private var filter: MediaType? = nil
    @State private var onlyMine = false
    @State private var sort = LaterSort.newest
    @State private var pick: Title?
    @State private var shownPicks: Set<TitleID> = []

    private var hasServices: Bool { !store.profile.serviceIDs.isEmpty }

    private var titles: [Title] {
        var list = store.watchlist.filter { filter == nil || $0.type == filter }
        if onlyMine && hasServices { list = list.filter { store.isOnMyServices($0) } }
        return LaterList.sorted(list, by: sort, dates: store.laterDates)
    }

    /// The suggested title, as long as it is still on the list.
    private var currentPick: Title? {
        guard let pick else { return nil }
        return store.watchlist.first { $0.id == pick.id }
    }

    private var summary: String {
        let count = store.watchlist.count
        var text = count == 1 ? "1 title saved" : "\(count) titles saved"
        if hasServices {
            let mine = store.watchlist.filter { store.isOnMyServices($0) }.count
            if mine > 0 { text += ", \(mine) on your services" }
        }
        return text
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Library").font(Velvet.display(.largeTitle))
                        .padding(.horizontal, 24)
                    LibrarySwitch(part: $part)
                        .padding(.horizontal, 24)
                    if !store.watchlist.isEmpty {
                        Text(summary).font(.subheadline).foregroundStyle(Velvet.muted)
                            .padding(.horizontal, 24)
                    }

                    if store.watchlist.isEmpty {
                        emptyState
                    } else {
                        pickArea
                        controls
                        list
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Velvet.ground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .task(id: store.watchlist.count) { await store.loadProviders(for: store.watchlist) }
        }
    }

    // MARK: Pick one for me

    @ViewBuilder
    private var pickArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = currentPick {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tonight from your list")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Velvet.pink)
                    NavigationLink(value: title) {
                        HStack(alignment: .top, spacing: 14) {
                            PosterView(url: title.posterURL(width: 185), width: 92)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(title.name).font(Velvet.display(.title3, weight: .semibold)).lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                Text(meta(for: title)).font(.caption).foregroundStyle(Velvet.muted)
                                PlatformTag(title: title)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 10) {
                        SeenPill(title: title)
                        Button("Pick another") { pickOne() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(16)
                .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Velvet.pink.opacity(0.6), lineWidth: 1))
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                Button {
                    pickOne()
                } label: {
                    Label("Pick one for me", systemImage: "dice")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(titles.isEmpty)
            }
        }
        .padding(.horizontal, 24)
    }

    private func pickOne() {
        let pool = titles
        guard !pool.isEmpty else { return }
        let preferred = Set(pool.filter { store.isOnMyServices($0) }.map(\.id))
        var next = LaterList.pick(from: pool, preferred: preferred, excluding: shownPicks)
        if next == nil {
            // Every title has had its turn: start again, but not with the one on screen.
            shownPicks = pool.count > 1 ? Set([pick?.id].compactMap { $0 }) : []
            next = LaterList.pick(from: pool, preferred: preferred, excluding: shownPicks)
        }
        guard let chosen = next else { return }
        shownPicks.insert(chosen.id)
        withAnimation(.snappy) { pick = chosen }
    }

    // MARK: Filters and sorting

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                typeButton("All", nil)
                typeButton("Series", .tv)
                typeButton("Movies", .movie)
            }
            .padding(4)
            .background(Velvet.surface, in: Capsule())

            HStack(spacing: 8) {
                if hasServices {
                    Chip(label: "On my services", selected: onlyMine) {
                        withAnimation(.snappy) { onlyMine.toggle() }
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Picker("Sort by", selection: $sort) {
                        ForEach(LaterSort.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Velvet.surface2, in: Capsule())
                }
                .accessibilityLabel("Sort by \(sort.rawValue)")
            }
        }
        .padding(.horizontal, 24)
    }

    private func typeButton(_ label: String, _ type: MediaType?) -> some View {
        let on = filter == type
        return Button {
            withAnimation(.snappy) { filter = type }
        } label: {
            Text(label)
                .font(.subheadline.weight(on ? .bold : .semibold))
                .foregroundStyle(on ? BijouColor.night : Color.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Velvet.pink : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: The list

    @ViewBuilder
    private var list: some View {
        if titles.isEmpty {
            Text(onlyMine ? "Nothing on your list streams on your services right now."
                          : "Nothing of this kind on your list yet.")
                .font(.subheadline)
                .foregroundStyle(Velvet.muted)
                .padding(.horizontal, 24)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(titles) { title in
                    LaterRow(title: title, meta: meta(for: title))
                }
            }
            .padding(.horizontal, 24)
        }
    }

    private func meta(for title: Title) -> String {
        var parts = [title.type.label]
        if let year = title.year { parts.append(year) }
        if title.voteCount > 0 { parts.append(String(format: "★ %.1f", title.voteAverage)) }
        return parts.joined(separator: " · ")
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "bookmark")
                .font(.system(size: 40))
                .foregroundStyle(Velvet.pink)
            Text("Nothing saved yet").font(Velvet.display(.title3, weight: .semibold))
            Text("Tap Later or the bookmark on any title and it waits for you here, with where to watch it.")
                .font(.subheadline)
                .foregroundStyle(Velvet.muted)
                .multilineTextAlignment(.center)
            Button("Browse your picks") { onBrowse() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 24)
    }
}

/// One saved title: what it is, where it streams, when it was saved, and quick actions.
private struct LaterRow: View {
    @Environment(AppStore.self) private var store
    let title: Title
    let meta: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: title) {
                HStack(alignment: .top, spacing: 12) {
                    PosterView(url: title.posterURL(width: 185), width: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title.name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Text(meta).font(.caption).foregroundStyle(Velvet.muted)
                        PlatformTag(title: title)
                        if let saved = store.savedDate(for: title) {
                            Text("Saved \(saved.formatted(.relative(presentation: .named)))")
                                .font(.caption)
                                .foregroundStyle(Velvet.muted)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .quickActions(for: title)

            HStack(spacing: 8) {
                SeenPill(title: title)
                ThumbButton(title: title, rating: .up, circle: 44)
                ThumbButton(title: title, rating: .down, circle: 44)
                Spacer(minLength: 0)
                Menu {
                    Button(role: .destructive) {
                        withAnimation(.snappy) { store.toggleWatchlist(title) }
                    } label: {
                        Label("Remove from Later", systemImage: "bookmark.slash")
                    }
                    Button {
                        withAnimation(.snappy) { store.hide(title) }
                    } label: {
                        Label("Not interested (hide)", systemImage: "eye.slash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Velvet.surface2, in: Circle())
                }
                .accessibilityLabel("More for \(title.name)")
            }
        }
        .padding(14)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
