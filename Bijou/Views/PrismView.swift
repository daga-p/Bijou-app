import SwiftUI

/// The Prism entry on the home screen, right under tonight's picks.
struct PrismCard: View {
    @Environment(AppStore.self) private var store
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PRISM")
                        .font(.caption.weight(.semibold))
                        .kerning(1.6)
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Not feeling these?")
                        .font(Velvet.display(.title2, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(store.prismChoice.map { "Last time: \($0.summary)" } ?? "Tell Bijou your mood. Get three gems.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "sparkles")
                    .font(Velvet.display(.title2))
                    .foregroundStyle(BijouColor.night)
                    .frame(width: 56, height: 56)
                    .background(Color.white, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [BijouColor.violet, BijouColor.magenta, BijouColor.pink],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Prism. Tell Bijou your mood and get three picks.")
        .accessibilityAddTraits(.isButton)
    }
}

/// Mood and time in, three gems out.
struct PrismView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var mood: Mood?
    @State private var time: TimeBudget = .twoHours
    @State private var candidates: [Title] = []
    @State private var gems: [Gem] = []
    @State private var shown: Set<TitleID> = []
    @State private var revealed = 0
    @State private var phase = Phase.choosing

    private enum Phase { case choosing, loading, results }

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch phase {
                    case .choosing: chooser
                    case .loading: loading
                    case .results: results
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Velvet.ground.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { if phase == .choosing { revealButton } }
            .overlay(alignment: .bottom) { UndoBar().padding(.bottom, 12) }
            .navigationTitle("Prism")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .tint(Velvet.pink)
        .preferredColorScheme(.dark)
        .onAppear {
            if mood == nil, let last = store.prismChoice {
                mood = last.mood
                time = last.time
            }
        }
        .onChange(of: store.hidden.count) {
            // A gem hidden with "Not for me" leaves the list and the next one steps in.
            guard phase == .results, let mood else { return }
            let hiddenIDs = store.hiddenIDs
            guard gems.contains(where: { hiddenIDs.contains($0.id) }) else { return }
            let kept = gems.filter { !hiddenIDs.contains($0.id) }
            let extra = store.prismGems(from: candidates, choice: PrismChoice(mood: mood, time: time), shown: shown)
            withAnimation(.snappy) { gems = kept + extra.prefix(3 - kept.count) }
            shown.formUnion(gems.map(\.id))
        }
    }

    // MARK: Step 1: choose

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What are you in the mood for?")
                    .font(Velvet.display(.title, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Two taps, three gems.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(Mood.allCases) { option in
                    MoodTile(mood: option, selected: mood == option) {
                        withAnimation(.snappy) { mood = option }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("How long have you got?")
                    .font(Velvet.display(.title3, weight: .semibold))
                    .foregroundStyle(.white)
                HStack(spacing: 8) {
                    ForEach(TimeBudget.allCases) { option in
                        let on = time == option
                        Button {
                            withAnimation(.snappy) { time = option }
                        } label: {
                            Text(option.label)
                                .font(.subheadline.weight(on ? .bold : .semibold))
                                .foregroundStyle(on ? BijouColor.night : Color.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(on ? Color.white : Velvet.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: time)
            }
        }
        .sensoryFeedback(.selection, trigger: mood)
    }

    private var revealButton: some View {
        Button("Show my three gems") {
            Task { await reveal() }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(mood == nil)
        .opacity(mood == nil ? 0.45 : 1)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Velvet.ground)
    }

    // MARK: Step 2: results

    private var loading: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Cutting your gems…").font(.subheadline).foregroundStyle(Velvet.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(gems.isEmpty ? "No gems this time" : "Your three gems")
                    .font(Velvet.display(.title, weight: .semibold))
                    .foregroundStyle(.white)
                if let mood {
                    Text(PrismChoice(mood: mood, time: time).summary)
                        .font(.subheadline)
                        .foregroundStyle(Velvet.muted)
                }
            }

            if gems.isEmpty {
                Text("Nothing new fits that mood and time right now. Try another mood, or give yourself a little longer.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
            }

            ForEach(Array(gems.enumerated()), id: \.element.id) { index, gem in
                if index < revealed {
                    GemCard(title: gem.title, matchPercent: gem.matchPercent, reason: gem.reason,
                            badge: index == 0 ? "Best match" : nil)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            HStack(spacing: 10) {
                Button("Change mood") {
                    withAnimation(.snappy) { phase = .choosing }
                }
                .buttonStyle(SecondaryButtonStyle())
                if !gems.isEmpty {
                    Button {
                        shuffle()
                    } label: {
                        Label("Shuffle", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.top, 4)

            Text("Data from TMDB. Streaming availability from JustWatch.")
                .font(.caption)
                .foregroundStyle(Velvet.muted)
        }
    }

    // MARK: Actions

    private func reveal() async {
        guard let mood else { return }
        let choice = PrismChoice(mood: mood, time: time)
        store.prismChoice = choice
        store.save()
        withAnimation(.snappy) { phase = .loading }
        candidates = await store.prismCandidates(for: choice)
        shown = []
        show(store.prismGems(from: candidates, choice: choice, shown: shown))
    }

    private func shuffle() {
        guard let mood else { return }
        var next = store.prismGems(from: candidates, choice: PrismChoice(mood: mood, time: time), shown: shown)
        if next.isEmpty {
            // Out of fresh titles: start the cycle again.
            shown = []
            next = store.prismGems(from: candidates, choice: PrismChoice(mood: mood, time: time), shown: shown)
        }
        show(next)
    }

    /// Reveals the gems one after another.
    private func show(_ next: [Gem]) {
        revealed = 0
        gems = next
        shown.formUnion(next.map(\.id))
        withAnimation(.snappy) { phase = .results }
        for index in next.indices {
            withAnimation(.spring(duration: 0.45).delay(0.15 + Double(index) * 0.18)) {
                revealed = index + 1
            }
        }
    }
}

private struct MoodTile: View {
    let mood: Mood
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: mood.icon)
                    .font(Velvet.display(.title3))
                    .foregroundStyle(selected ? BijouColor.night : Velvet.pink)
                Text(mood.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? BijouColor.night : Color.white)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .background(selected ? Velvet.pink : Velvet.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? Color.clear : Velvet.line))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mood.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
