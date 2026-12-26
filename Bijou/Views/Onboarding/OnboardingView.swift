import SwiftUI

/// Five short steps: genres you love, what you'd rather skip, titles you've seen (thumbs),
/// people, services you pay for.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    var onBack: () -> Void = {}
    @State private var step = 0
    private let stepCount = 5

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch step {
                case 0: GenreStep()
                case 1: AvoidStep()
                case 2: RateStep()
                case 3: PeopleStep()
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
            if step == 2 {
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
                                // A genre can't be loved and ruled out at once.
                                store.profile.dislikedGenreKeys.remove(genre.id)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
        }
    }
}

/// "Anything you'd rather skip?" Genres, titles and people that must never be suggested.
private struct AvoidStep: View {
    @Environment(AppStore.self) private var store
    @State private var titleQuery = ""
    @State private var titleResults: [Title] = []
    @State private var personQuery = ""
    @State private var personResults: [Person] = []

    /// Anime has no TMDB genre of its own, so it is offered through Animation and the taste rules.
    private var genres: [GenreOption] {
        GenreOption.all.filter { $0.id != "anime" && !store.profile.favoriteGenreKeys.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle(title: "Anything you'd rather skip?",
                          subtitle: "Bijou will never suggest these. Everything here is optional.")

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "Genres")
                    FlowLayout {
                        ForEach(genres) { genre in
                            Chip(label: genre.name, selected: store.profile.dislikedGenreKeys.contains(genre.id)) {
                                if store.profile.dislikedGenreKeys.contains(genre.id) {
                                    store.profile.dislikedGenreKeys.remove(genre.id)
                                } else {
                                    store.profile.dislikedGenreKeys.insert(genre.id)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "Movies and series")
                    SearchField(text: $titleQuery, prompt: "A title you didn't enjoy")
                    if !store.hidden.isEmpty {
                        FlowLayout {
                            ForEach(Array(store.hidden.prefix(12))) { title in
                                Chip(label: title.name, selected: true) { store.unhide(title) }
                            }
                        }
                    }
                    ForEach(Array(titleResults.prefix(5))) { title in
                        AvoidRow(name: title.name, detail: [title.type.label, title.year].compactMap { $0 }.joined(separator: " · "),
                                 imageURL: title.posterURL(width: 92), picked: store.hiddenIDs.contains(title.id)) {
                            if store.hiddenIDs.contains(title.id) { store.unhide(title) } else { store.hide(title) }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: "Actors and directors")
                    SearchField(text: $personQuery, prompt: "Someone you'd rather not watch")
                    if !store.profile.dislikedPeople.isEmpty {
                        FlowLayout {
                            ForEach(store.profile.dislikedPeople) { person in
                                Chip(label: person.name, selected: true) { toggle(person) }
                            }
                        }
                    }
                    ForEach(Array(personResults.prefix(5))) { person in
                        AvoidRow(name: person.name, detail: person.department ?? "", imageURL: person.photoURL,
                                 picked: store.profile.dislikedPeople.contains(where: { $0.id == person.id })) {
                            toggle(person)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: titleQuery) {
            guard titleQuery.count >= 2 else { titleResults = []; return }
            try? await Task.sleep(for: .milliseconds(300)) // debounce typing
            guard !Task.isCancelled else { return }
            titleResults = (try? await store.tmdb?.searchMulti(titleQuery)) ?? []
        }
        .task(id: personQuery) {
            guard personQuery.count >= 2 else { personResults = []; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            personResults = (try? await store.tmdb?.searchPeople(personQuery)) ?? []
        }
    }

    private func toggle(_ person: Person) {
        if store.profile.dislikedPeople.contains(where: { $0.id == person.id }) {
            store.profile.dislikedPeople.removeAll { $0.id == person.id }
        } else {
            store.profile.dislikedPeople.append(person)
            // Someone can't be a favourite and ruled out at once.
            store.profile.favoritePeople.removeAll { $0.id == person.id }
        }
    }
}

private struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One search result in the "rather skip" step: tap to rule it out, tap again to take that back.
private struct AvoidRow: View {
    let name: String
    let detail: String
    let imageURL: URL?
    let picked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AsyncImage(url: imageURL) { $0.resizable().scaledToFill() } placeholder: { Velvet.surface2 }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(.white).lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(Velvet.muted)
                    }
                }
                Spacer()
                Image(systemName: picked ? "eye.slash.fill" : "eye.slash")
                    .font(.title3)
                    .foregroundStyle(picked ? Velvet.pink : Velvet.muted)
                    .accessibilityHidden(true)
            }
            .padding(10)
            .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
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
        let found = ((try? await tmdb.discover(.tv, genreIDs: profile.likedGenreIDs(for: .tv), excludedGenreIDs: blocked,
                                                serviceIDs: [], region: profile.region)) ?? []).filter(taste.allows)
        var series = found
        if profile.favoriteGenreKeys.contains("reality") {
            // Reality shows are too thinly rated to surface in the general search: put some up front.
            let reality = Array(((try? await tmdb.realityShows(region: profile.region)) ?? []).filter(taste.allows).prefix(8))
            series = reality + series.filter { show in !reality.contains { $0.id == show.id } }
        }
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
                store.profile.dislikedPeople.removeAll { $0.id == person.id }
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
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepTitle(title: "Which services do you pay for?",
                          subtitle: "Bijou favours what you can watch right now. The list depends on your country.")
                HStack(spacing: 4) {
                    Text("Country").font(.subheadline).foregroundStyle(Velvet.muted)
                    Picker("Country", selection: $store.profile.region) {
                        ForEach(Country.choices(including: store.profile.region), id: \.self) { code in
                            Text(Country.name(code)).tag(code)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Velvet.pink)
                }
                .onChange(of: store.profile.region) { store.forgetProviders() }
                ServicePicker()
                Text("You can bring in your watch history from other apps later, in the Library tab.")
                    .font(.footnote).foregroundStyle(Velvet.muted)
            }
            .padding(.horizontal, 24)
        }
        .background(Velvet.ground)
    }
}
