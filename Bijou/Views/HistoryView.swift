import SwiftUI
import UniformTypeIdentifiers

/// Connected sources and your watch history.
struct HistoryView: View {
    @Environment(AppStore.self) private var store
    @State private var showImporter = false
    @State private var importStatus: String?
    @State private var importing = false
    @State private var editingProfile = false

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
                    SourceRow(name: "Trakt", detail: "Coming next: one login that covers many apps", icon: "link", available: false)
                    SourceRow(name: "Max, Prime Video, Disney+", detail: "These services have no history API. Mark titles as watched instead.", icon: "info.circle", available: false)
                } header: {
                    Text("Your sources")
                }

                Section("Watched (\(store.watched.count))") {
                    if store.watched.isEmpty {
                        Text("Nothing yet. Import Netflix history or mark titles as watched.").foregroundStyle(.secondary)
                    }
                    ForEach(store.watched.sorted { ($0.lastWatched ?? .distantPast) > ($1.lastWatched ?? .distantPast) }) { item in
                        NavigationLink(value: item.title) {
                            VStack(alignment: .leading) {
                                TitleRow(title: item.title)
                                Text("\(item.source.label)\(item.count > 1 ? " · \(item.count) views" : "")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Remove", role: .destructive) { store.removeWatched(item.id) } }
                    }
                }
            }
            .navigationTitle("My watching")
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
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                guard case .success(let url) = result else { return }
                Task { await importFile(url) }
            }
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
