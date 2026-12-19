import SwiftUI

/// Four short steps: genres, actors, favourite titles, services you pay for.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    @State private var step = 0
    private let steps = ["Genres", "Actors", "Favourites", "Services"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ProgressView(value: Double(step + 1), total: Double(steps.count))
                    .padding(.horizontal)
                Group {
                    switch step {
                    case 0: GenreStep()
                    case 1: PeopleStep()
                    case 2: FavoriteTitlesStep()
                    default: ServicesStep()
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)

                HStack {
                    if step > 0 {
                        Button("Back") { step -= 1 }
                    }
                    Spacer()
                    Button(step == steps.count - 1 ? "Show my picks" : "Next") {
                        if step == steps.count - 1 { store.completeOnboarding() } else { step += 1 }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(step == 0 && store.profile.favoriteGenreKeys.isEmpty)
                }
                .padding()
            }
            .navigationTitle(steps[step])
        }
    }
}

private struct StepHeader: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GenreStep: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BijouLogo(size: 28)
                    .padding(.bottom, 4)
                StepHeader(text: "Welcome! Pick the genres you enjoy. Choose as many as you like.")
                FlowLayout {
                    ForEach(GenreOption.all) { genre in
                        Chip(label: genre.name, selected: store.profile.favoriteGenreKeys.contains(genre.id)) {
                            if store.profile.favoriteGenreKeys.contains(genre.id) {
                                store.profile.favoriteGenreKeys.remove(genre.id)
                            } else {
                                store.profile.favoriteGenreKeys.insert(genre.id)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }
}

private struct PeopleStep: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var results: [Person] = []

    var body: some View {
        List {
            Section { StepHeader(text: "Who do you love watching? Search for actors or directors.") }
            if !store.profile.favoritePeople.isEmpty {
                Section("Your picks") {
                    FlowLayout {
                        ForEach(store.profile.favoritePeople) { person in
                            Chip(label: person.name, selected: true) {
                                store.profile.favoritePeople.removeAll { $0.id == person.id }
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(results) { person in
                    Button {
                        if !store.profile.favoritePeople.contains(person) { store.profile.favoritePeople.append(person) }
                    } label: {
                        HStack {
                            AsyncImage(url: person.photoURL) { $0.resizable().scaledToFill() } placeholder: { Color(.tertiarySystemFill) }
                                .frame(width: 40, height: 40).clipShape(Circle())
                            VStack(alignment: .leading) {
                                Text(person.name)
                                if let dept = person.department { Text(dept).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if store.profile.favoritePeople.contains(person) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Actor or director")
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(300)) // debounce typing
            guard !Task.isCancelled else { return }
            results = (try? await store.tmdb?.searchPeople(query)) ?? []
        }
    }
}

private struct FavoriteTitlesStep: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var results: [Title] = []

    var body: some View {
        List {
            Section { StepHeader(text: "Add a few movies and series you loved. These drive \"more like this\".") }
            if !store.profile.favoriteTitles.isEmpty {
                Section("Your picks") {
                    FlowLayout {
                        ForEach(store.profile.favoriteTitles) { title in
                            Chip(label: title.name, selected: true) { store.toggleFavorite(title) }
                        }
                    }
                }
            }
            Section {
                ForEach(results) { title in
                    Button { store.toggleFavorite(title) } label: {
                        HStack {
                            TitleRow(title: title)
                            if store.isFavorite(title) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movie or series")
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            results = (try? await store.tmdb?.searchMulti(query)) ?? []
        }
    }
}

struct ServicesStep: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(text: "Which services do you pay for? We'll favour what you can watch right now (region: \(store.profile.region)).")
                FlowLayout {
                    ForEach(StreamingService.common) { service in
                        Chip(label: service.name, selected: store.profile.serviceIDs.contains(service.id)) {
                            if store.profile.serviceIDs.contains(service.id) {
                                store.profile.serviceIDs.remove(service.id)
                            } else {
                                store.profile.serviceIDs.insert(service.id)
                            }
                        }
                    }
                }
                Text("You can import your Netflix history later from My watching.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
    }
}
