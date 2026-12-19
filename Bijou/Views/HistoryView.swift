import SwiftUI
import UniformTypeIdentifiers

/// Connected sources and your watch history.
struct HistoryView: View {
    @Environment(AppStore.self) private var store
    @State private var showImporter = false
    @State private var importStatus: String?
    @State private var importing = false
    @State private var editingProfile = false
    @State private var showTraktConnect = false
    @State private var traktStatus: String?
    @State private var traktImporting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showImporter = true } label: {
                        SourceRow(name: "Import a file",
                                  detail: importing ? "Importing…" : "From Netflix, Letterboxd, IMDb or TV Time. Bijou works out which.",
                                  icon: "square.and.arrow.down", available: true)
                    }
                    .disabled(importing)
                    if let importStatus { Text(importStatus).font(.footnote).foregroundStyle(.secondary) }
                    DisclosureGroup("How to get your file") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("**Netflix:** on netflix.com go to Account, pick your profile, open Viewing activity, scroll down and tap Download all.")
                            Text("**Letterboxd:** on letterboxd.com go to Settings, Data, Export your data. Unzip it, then pick watched.csv, ratings.csv or watchlist.csv.")
                            Text("**IMDb:** on imdb.com open Your ratings or Your watchlist and choose Export.")
                            Text("**TV Time:** use the CSV files from the data export you requested before it closed.")
                            Text("Save the file to Files on your iPhone, then import it here. You can pick several files at once.")
                        }
                        .font(.footnote)
                    }
                    traktRows
                    SourceRow(name: "Max, Prime Video, Disney+", detail: "These services have no history API. Mark titles as watched instead.", icon: "info.circle", available: false)
                } header: {
                    Text("Your sources")
                }
                .listRowBackground(Velvet.surface)

                comingUpSection

                if !store.watchlist.isEmpty {
                    Section("Saved for later (\(store.watchlist.count))") {
                        ForEach(store.watchlist) { title in
                            NavigationLink(value: title) { TitleRow(title: title) }
                                .swipeActions { Button("Remove", role: .destructive) { store.toggleWatchlist(title) } }
                                .quickActions(for: title)
                        }
                    }
                    .listRowBackground(Velvet.surface)
                }

                Section("Seen (\(store.watched.count))") {
                    if store.watched.isEmpty {
                        Text("Nothing yet. Tap Seen or a thumb on any title, connect Trakt or import a file.").foregroundStyle(.secondary)
                    }
                    ForEach(store.watched.sorted { ($0.lastWatched ?? .distantPast) > ($1.lastWatched ?? .distantPast) }) { item in
                        NavigationLink(value: item.title) {
                            VStack(alignment: .leading) {
                                TitleRow(title: item.title)
                                HStack(spacing: 6) {
                                    if let rating = item.rating {
                                        Image(systemName: rating == .up ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                                            .foregroundStyle(rating == .up ? Velvet.pink : Velvet.muted)
                                            .accessibilityLabel(rating == .up ? "Thumbs up" : "Thumbs down")
                                    }
                                    Text("\(item.source.label)\(item.count > 1 ? " · \(item.count) views" : "")")
                                }
                                .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Remove", role: .destructive) { store.removeWatched(item.id) } }
                        .quickActions(for: item.title)
                    }
                }
                .listRowBackground(Velvet.surface)

                if !store.hidden.isEmpty {
                    Section {
                        DisclosureGroup("Hidden with Not for me (\(store.hidden.count))") {
                            ForEach(store.hidden) { title in
                                HStack {
                                    TitleRow(title: title)
                                    Button("Restore") { withAnimation(.snappy) { store.unhide(title) } }
                                        .buttonStyle(.borderless)
                                        .font(.subheadline.weight(.semibold))
                                }
                            }
                        }
                    }
                    .listRowBackground(Velvet.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Velvet.ground.ignoresSafeArea())
            .navigationTitle("Library")
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .toolbar {
                Button("Edit taste") { editingProfile = true }
            }
            .sheet(isPresented: $editingProfile, onDismiss: {
                store.save()
                Task { await store.refresh() }
            }) {
                NavigationStack {
                    VStack {
                        ServicesStep()
                        Button("Redo the taste quiz") {
                            store.profile.onboarded = false
                            editingProfile = false
                        }
                        .padding()
                    }
                    .navigationTitle("Your services")
                    .toolbar { Button("Done") { editingProfile = false } }
                }
            }
            .sheet(isPresented: $showTraktConnect) {
                TraktConnectView { Task { await importTrakt() } }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText],
                          allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                Task { await importFiles(urls) }
            }
        }
    }

    @ViewBuilder
    private var traktRows: some View {
        if store.trakt == nil {
            SourceRow(name: "Trakt", detail: "Add your Trakt Client ID to Config/Secrets.xcconfig to turn this on", icon: "link", available: false)
        } else if store.isTraktConnected {
            Button { Task { await importTrakt() } } label: {
                SourceRow(name: "Trakt · connected",
                          detail: traktImporting ? "Importing…" : traktSyncText,
                          icon: "arrow.triangle.2.circlepath", available: true)
            }
            .disabled(traktImporting)
            if let traktStatus { Text(traktStatus).font(.footnote).foregroundStyle(.secondary) }
            Button("Disconnect Trakt", role: .destructive) {
                Task { await store.disconnectTrakt(); traktStatus = nil }
            }
            .font(.footnote)
        } else {
            Button { showTraktConnect = true } label: {
                SourceRow(name: "Trakt", detail: "Connect once to bring in everything you've logged there", icon: "link", available: true)
            }
            if let traktStatus { Text(traktStatus).font(.footnote).foregroundStyle(.orange) }
        }
    }

    private var traktSyncText: String {
        guard let last = store.traktLastSync else { return "Tap to import your history" }
        return "Last imported \(last.formatted(.relative(presentation: .named))). Tap to import again"
    }

    private func importTrakt() async {
        traktImporting = true
        defer { traktImporting = false }
        do {
            let (matched, total) = try await store.importTrakt()
            traktStatus = total == 0 ? "No watched titles found on Trakt yet." : "Imported \(matched) of \(total) titles from Trakt."
        } catch {
            traktStatus = error.localizedDescription
        }
    }

    /// "Coming up": next episodes of followed series, and a nudge to follow the ones the user loved.
    @ViewBuilder
    private var comingUpSection: some View {
        let suggestions = store.lovedSeriesNotFollowed
        if !store.following.isEmpty || !suggestions.isEmpty {
            Section("Coming up") {
                ForEach(store.upcoming) { episode in
                    NavigationLink(value: episode.show) {
                        HStack(spacing: 12) {
                            PosterView(url: episode.show.posterURL(width: 185), width: 44, radius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(episode.show.name).font(.headline).lineLimit(1)
                                Text(episode.isSeasonStart ? "Season \(episode.season) starts" : "Season \(episode.season), episode \(episode.episode)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Text(Calendar.current.isDateInToday(episode.airDate) ? "Today" : episode.airDate.formatted(.dateTime.day().month(.abbreviated)))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Velvet.pink)
                        }
                    }
                }
                if store.upcoming.isEmpty, !store.following.isEmpty {
                    Text("No dates announced yet for the \(store.following.count) series you follow. Bijou keeps checking.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !suggestions.isEmpty {
                    Button {
                        Task { await followLoved(suggestions) }
                    } label: {
                        SourceRow(name: "Follow the \(suggestions.count) series you loved",
                                  detail: "Get an alert when a new season or episode arrives",
                                  icon: "bell.badge", available: true)
                    }
                }
            }
            .listRowBackground(Velvet.surface)
        }
    }

    private func followLoved(_ shows: [Title]) async {
        if await EpisodeAlerts.status() == .notDetermined { _ = await EpisodeAlerts.requestPermission() }
        for show in shows where !store.isFollowing(show) { store.following.append(show) }
        store.save()
        await store.refreshUpcoming()
    }

    private func importFiles(_ urls: [URL]) async {
        importing = true
        defer { importing = false }
        var messages: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let csv = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else {
                messages.append("Couldn't read \(url.lastPathComponent).")
                continue
            }
            if let summary = await store.importHistory(csv: csv, fileName: url.lastPathComponent) {
                messages.append(summary.message)
            } else {
                messages.append("\(url.lastPathComponent) doesn't look like a history file Bijou knows.")
            }
            importStatus = messages.joined(separator: "\n")
        }
        importStatus = messages.joined(separator: "\n")
        await store.refresh()
    }
}

private struct SourceRow: View {
    let name: String
    let detail: String
    let icon: String
    let available: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 28).foregroundStyle(available ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
