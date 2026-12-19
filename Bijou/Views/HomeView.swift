import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @State private var filter: MediaType? = nil

    private var picks: [Recommendation] {
        store.recommendations.filter { filter == nil || $0.title.type == filter }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Type", selection: $filter) {
                    Text("All").tag(MediaType?.none)
                    Text("Movies").tag(MediaType?.some(.movie))
                    Text("Series").tag(MediaType?.some(.tv))
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)

                if let error = store.lastError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }

                if !store.trending.isEmpty && filter == nil {
                    Section("Everyone's watching") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(store.trending.prefix(15)) { title in
                                    NavigationLink(value: title) {
                                        PosterView(url: title.posterURL(width: 185), width: 100)
                                    }
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }

                Section("Top picks for you") {
                    ForEach(picks.prefix(60)) { rec in
                        NavigationLink(value: rec.title) {
                            TitleRow(title: rec.title, reasons: rec.reasons, trending: rec.isTrending)
                        }
                        .swipeActions {
                            Button("Seen it") { store.markWatched(rec.title) }.tint(.green)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if store.isLoading && store.recommendations.isEmpty { ProgressView("Finding picks…") }
            }
            .navigationTitle("For you")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BijouMark().frame(width: 28, height: 28) }
            }
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .refreshable { await store.refresh() }
            .task { if store.recommendations.isEmpty { await store.refresh() } }
        }
    }
}

struct SearchView: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var results: [Title] = []

    var body: some View {
        NavigationStack {
            List(results) { title in
                NavigationLink(value: title) { TitleRow(title: title) }
            }
            .listStyle(.plain)
            .overlay {
                if query.isEmpty { ContentUnavailableView("Search movies and series", systemImage: "magnifyingglass") }
            }
            .navigationTitle("Search")
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .searchable(text: $query, prompt: "Title")
            .task(id: query) {
                guard query.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                results = (try? await store.tmdb?.searchMulti(query)) ?? []
            }
        }
    }
}
