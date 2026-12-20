import SwiftUI

/// Settings: the "only my services" switch, the services themselves, region and taste.
struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// What the settings were when the sheet opened, to know whether picks need reloading.
    @State private var before: Snapshot?

    private struct Snapshot: Equatable {
        let onlyMine: Bool
        let services: Set<Int>
        let region: String
    }

    private var snapshot: Snapshot {
        Snapshot(onlyMine: store.onlyMyServices, services: store.profile.serviceIDs, region: store.profile.region)
    }

    private static let regions = ["AU", "BR", "CA", "DE", "ES", "FR", "GB", "IE", "IT", "MX", "NL", "PL", "PT", "SE", "US"]

    private var regionCodes: [String] {
        let all = Self.regions.contains(store.profile.region) ? Self.regions : Self.regions + [store.profile.region]
        return all.sorted { regionName($0) < regionName($1) }
    }

    private func regionName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    var body: some View {
        @Bindable var store = store
        let hasServices = !store.profile.serviceIDs.isEmpty
        NavigationStack {
            Form {
                Section {
                    Toggle("Only show titles on my services", isOn: $store.onlyMyServices)
                        .tint(Velvet.pink)
                        .disabled(!hasServices)
                } header: {
                    Text("Streaming")
                } footer: {
                    Text(hasServices
                         ? "When this is on, your picks, Trending, Prism and Ask Bijou show only what streams on the services below. Search still finds everything."
                         : "Choose at least one service below to use this switch.")
                }
                .listRowBackground(Velvet.surface)

                Section {
                    FlowLayout {
                        ForEach(StreamingService.common) { service in
                            Chip(label: service.name, selected: store.profile.serviceIDs.contains(service.id)) {
                                toggle(service)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    Picker("Country", selection: $store.profile.region) {
                        ForEach(regionCodes, id: \.self) { code in
                            Text(regionName(code)).tag(code)
                        }
                    }
                } header: {
                    Text("Services you pay for")
                } footer: {
                    Text("The country decides which service a title streams on.")
                }
                .listRowBackground(Velvet.surface)

                Section("Your taste") {
                    Button("Redo the taste quiz") {
                        store.profile.onboarded = false
                        store.save()
                        dismiss()
                    }
                }
                .listRowBackground(Velvet.surface)

                Section {
                    Text("Bijou is free and has no ads. Everything you mark stays on this iPhone.")
                        .font(.footnote)
                        .foregroundStyle(Velvet.muted)
                    Link("Privacy policy", destination: AppInfo.privacyURL)
                    Link("Help and contact", destination: AppInfo.supportURL)
                    LabeledContent("Version", value: AppInfo.version)
                } header: {
                    Text("About")
                }
                .listRowBackground(Velvet.surface)

                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Image("TMDBLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 14)
                            .accessibilityLabel("TMDB")
                        Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    }
                    .padding(.vertical, 4)
                    Text("Titles, posters, scores and viewer reviews come from TMDB. Where-to-watch data comes from JustWatch.")
                    if store.trakt != nil {
                        Text("Bijou uses Trakt but is not endorsed or certified by Trakt.")
                    }
                    Text("Netflix, Letterboxd, IMDb, TV Time and the names of streaming services belong to their owners. Bijou is not affiliated with any of them.")
                    Link("themoviedb.org", destination: AppInfo.tmdbURL)
                    Link("justwatch.com", destination: AppInfo.justWatchURL)
                } header: {
                    Text("Credits")
                }
                .font(.footnote)
                .foregroundStyle(Velvet.muted)
                .listRowBackground(Velvet.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Velvet.ground.ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { if before == nil { before = snapshot } }
        .onDisappear { applyChanges() }
    }

    private func toggle(_ service: StreamingService) {
        if store.profile.serviceIDs.contains(service.id) {
            store.profile.serviceIDs.remove(service.id)
            // The switch has nothing to filter by without services.
            if store.profile.serviceIDs.isEmpty { store.onlyMyServices = false }
        } else {
            store.profile.serviceIDs.insert(service.id)
        }
    }

    private func applyChanges() {
        store.save()
        guard let before, before != snapshot else { return }
        if before.region != snapshot.region { store.forgetProviders() }
        Task { await store.refresh() }
    }
}

/// The gear that opens Settings.
struct SettingsButton: View {
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "gearshape")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel("Settings")
        .sheet(isPresented: $showing) { SettingsView() }
    }
}
