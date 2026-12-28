import SwiftUI

/// The slim Prism entry on the home screen.
struct PrismCard: View {
    @Environment(AppStore.self) private var store
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(BijouColor.night)
                    .frame(width: 40, height: 40)
                    .background(Color.white, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not feeling these?")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(store.prismChoice.map { "Prism, last time: \($0.summary)" } ?? "Prism picks three for your mood")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(
                LinearGradient(colors: [BijouColor.violet, BijouColor.magenta],
                               startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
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

    /// The moods, three to a row, so all of them sit on one screen.
    private var moodRows: [[Mood]] {
        let all = Mood.allCases
        return stride(from: 0, to: all.count, by: 3).map { Array(all[$0..<min($0 + 3, all.count)]) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if phase == .choosing {
                    // Everything on one screen. Scrolling only comes back when the text
                    // is set so large that the moods no longer fit.
                    ViewThatFits(in: .vertical) {
                        chooser(fills: true)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 8)
                        ScrollView {
                            chooser(fills: false)
                                .padding(.horizontal, 16)
                                .padding(.top, 4)
                                .padding(.bottom, 16)
                        }
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if phase == .loading { loading } else { results }
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

    private func chooser(fills: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What are you in the mood for?")
                .font(Velvet.display(.title2, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            VStack(spacing: 8) {
                ForEach(moodRows, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(row) { option in
                            MoodTile(mood: option, selected: mood == option, fills: fills) {
                                withAnimation(.snappy) { mood = option }
                            }
                        }
                        // Keeps the tiles of a short last row the same width as the others.
                        ForEach(0..<(3 - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("How long have you got?")
                    .font(Velvet.display(.headline, weight: .semibold))
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    ForEach(TimeBudget.allCases) { option in
                        let on = time == option
                        Button {
                            withAnimation(.snappy) { time = option }
                        } label: {
                            Text(option.label)
                                .font(.subheadline.weight(on ? .bold : .semibold))
                                .foregroundStyle(on ? BijouColor.night : Color.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.horizontal, 4)
                                .frame(maxWidth: .infinity, minHeight: 44)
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
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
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
    /// True when the tile may grow to share out spare height on a tall phone.
    var fills = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: mood.icon)
                    .font(.title3)
                    .foregroundStyle(selected ? BijouColor.night : Velvet.pink)
                    .frame(height: 24)
                Text(mood.label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(selected ? BijouColor.night : Color.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: fills ? 124 : nil)
            .background(selected ? Velvet.pink : Velvet.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? Color.clear : Velvet.line))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mood.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
