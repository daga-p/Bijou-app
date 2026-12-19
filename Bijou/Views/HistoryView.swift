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
                        SourceRow(name: "Netflix", detail: importing ? "Importing…" : "Import your viewing history (CSV)", icon: "square.and.arrow.down", available: true)
                    }
                    .disabled(importing)
                    if let importStatus { Text(importStatus).font(.footnote).foregroundStyle(.secondary) }
                    DisclosureGroup("How to get the Netflix file") {
                        Text("On netflix.com go to Account, pick your profile, open Viewing activity, scroll down and tap Download all. Save the file to Files, then import it here.")
                            .font(.footnote)
                    }
                    traktRows
                    SourceRow(name: "Max, Prime Video, Disney+", detail: "These services have no history API. Mark titles as watched instead.", icon: "info.circle", available: false)
                } header: {
                    Text("Your sources")
                }
                .listRowBackground(Velvet.surface)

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
                        Text("Nothing yet. Tap Seen or a thumb on any title, connect Trakt or import your Netflix history.").foregroundStyle(.secondary)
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
            }
            .scrollContentBackground(.hidden)
            .background(Velvet.ground.ignoresSafeArea())
            .navigationTitle("Seen")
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
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                guard case .success(let url) = result else { return }
                Task { await importFile(url) }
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

    private func importFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let csv = try? String(contentsOf: url, encoding: .utf8) else {
            importStatus = "Couldn't read that file."
            return
        }
        importing = true
        let (matched, total) = await store.importNetflix(csv: csv)
        importing = false
        importStatus = total == 0 ? "No titles found in that file." : "Matched \(matched) of \(total) titles."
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
