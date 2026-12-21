import SwiftUI

/// Four short steps: genres, titles you've seen (thumbs), people, services you pay for.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    var onBack: () -> Void = {}
    @State private var step = 0
    private let stepCount = 4

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch step {
                case 0: GenreStep()
                case 1: RateStep()
                case 2: PeopleStep()
                default: ServicesStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer
        }
        .background(Velvet.ground.ignoresSafeArea())
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                if step == 0 { onBack() } else { step -= 1 }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Velvet.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            HStack(spacing: 6) {
                ForEach(0..<stepCount, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Velvet.pink : Velvet.surface2)
                        .frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step + 1) of \(stepCount)")

            // Skips this step only, so the services step is still offered.
            Button("Skip") {
                if step == stepCount - 1 { store.completeOnboarding() } else { step += 1 }
            }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Velvet.muted)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if step == 1 {
                let rated = store.watched.filter { $0.rating != nil }.count
                Text(rated == 0 ? "Every thumb sharpens your picks." : "\(rated) rated. Every thumb sharpens your picks.")
                    .font(.footnote)
                    .foregroundStyle(Velvet.muted)
            }
            Button(step == stepCount - 1 ? "Show my picks" : "Continue") {
                if step == stepCount - 1 { store.completeOnboarding() } else { step += 1 }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 16)
    }
}

private struct StepTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Velvet.display(.title)).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle).font(.subheadline).foregroundStyle(Velvet.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GenreStep: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle(title: "What do you love?", subtitle: "Pick the genres you enjoy. Choose as many as you like.")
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
            .padding(.horizontal, 24)
        }
    }
}

/// "Seen any of these?" A grid of well-known titles with thumbs under each.
private struct RateStep: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var suggestions: [Title] = []
    @State private var results: [Title] = []

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    private var shown: [Title] { query.count >= 2 ? results : suggestions }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepTitle(title: "Seen any of these?", subtitle: "Thumbs up or down. Leave the ones you haven't watched.")
                SearchField(text: $query, prompt: "Or search a movie or series")
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(shown) { title in
                        RateCard(title: title)
                    }
                }
            }
            .padding(.horizontal, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task { await loadSuggestions() }
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(300)) // debounce typing
            guard !Task.isCancelled else { return }
            results = (try? await store.tmdb?.searchMulti(query)) ?? []
        }
    }

    private func loadSuggestions() async {
        guard suggestions.isEmpty, let tmdb = store.tmdb else { return }
        let profile = store.profile
        let taste = TasteFilter(profile: profile)
        let blocked = taste.excludedGenreIDs
        let movies = ((try? await tmdb.discover(.movie, genreIDs: profile.likedGenreIDs(for: .movie), excludedGenreIDs: blocked,
                                                serviceIDs: [], region: profile.region)) ?? []).filter(taste.allows)
        let series = ((try? await tmdb.discover(.tv, genreIDs: profile.likedGenreIDs(for: .tv), excludedGenreIDs: blocked,
                                                serviceIDs: [], region: profile.region)) ?? []).filter(taste.allows)
        var mixed: [Title] = []
        for index in 0..<max(movies.count, series.count) {
            if index < series.count { mixed.append(series[index]) }
            if index < movies.count { mixed.append(movies[index]) }
        }
        if mixed.isEmpty { mixed = ((try? await tmdb.trending()) ?? []).filter(taste.allows) }
        suggestions = Array(mixed.prefix(30))
    }
}

private struct RateCard: View {
    @Environment(AppStore.self) private var store
    let title: Title

    var body: some View {
        VStack(spacing: 8) {
            FlexPoster(url: title.posterURL())
                .opacity(store.rating(for: title.id) == .down ? 0.5 : 1)
                .accessibilityLabel(title.name)
            Text(title.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            HStack(spacing: 6) {
                ThumbButton(title: title, rating: .down)
                ThumbButton(title: title, rating: .up)
            }
        }
    }
}

private struct PeopleStep: View {
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var results: [Person] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepTitle(title: "Who do you love watching?", subtitle: "Search for actors or directors. You can skip this.")
                SearchField(text: $query, prompt: "Actor or director")
                if !store.profile.favoritePeople.isEmpty {
                    FlowLayout {
                        ForEach(store.profile.favoritePeople) { person in
                            Chip(label: person.name, selected: true) {
                                store.profile.favoritePeople.removeAll { $0.id == person.id }
                            }
                        }
                    }
                }
                ForEach(results) { person in
                    PersonRow(person: person)
                }
            }
            .padding(.horizontal, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(300)) // debounce typing
            guard !Task.isCancelled else { return }
            results = (try? await store.tmdb?.searchPeople(query)) ?? []
        }
    }
}

private struct PersonRow: View {
    @Environment(AppStore.self) private var store
    let person: Person

    var body: some View {
        let picked = store.profile.favoritePeople.contains(person)
        Button {
            if picked {
                store.profile.favoritePeople.removeAll { $0.id == person.id }
            } else {
                store.profile.favoritePeople.append(person)
            }
        } label: {
            HStack(spacing: 12) {
                AsyncImage(url: person.photoURL) { $0.resizable().scaledToFill() } placeholder: { Velvet.surface2 }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).foregroundStyle(.white)
                    if let department = person.department {
                        Text(department).font(.caption).foregroundStyle(Velvet.muted)
                    }
                }
                Spacer()
                Image(systemName: picked ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(picked ? Velvet.pink : Velvet.muted)
            }
            .padding(10)
            .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

struct ServicesStep: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle(title: "Which services do you pay for?",
                          subtitle: "Bijou favours what you can watch right now (region: \(store.profile.region)).")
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
                Text("You can bring in your watch history from other apps later, in the Library tab.")
                    .font(.footnote).foregroundStyle(Velvet.muted)
            }
            .padding(.horizontal, 24)
        }
        .background(Velvet.ground)
    }
}
