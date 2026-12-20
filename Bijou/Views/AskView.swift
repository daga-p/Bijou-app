import SwiftUI

/// Ask Bijou: describe what you fancy in plain words, or type a title.
struct AskView: View {
    @Environment(AppStore.self) private var store

    @State private var text = ""
    @State private var answer: AskAnswer?
    @State private var asked = ""
    @State private var isThinking = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ask Bijou")
                            .font(Velvet.display(.largeTitle, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Describe what you fancy, or type a title.")
                            .font(.subheadline)
                            .foregroundStyle(Velvet.muted)
                    }

                    field

                    if isThinking {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Looking…").font(.subheadline).foregroundStyle(Velvet.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                    } else if let answer {
                        results(answer)
                    } else {
                        suggestions
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Velvet.ground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").foregroundStyle(Velvet.pink).accessibilityHidden(true)
            TextField("A funny thriller under two hours", text: $text)
                .submitLabel(.search)
                .focused($focused)
                .onSubmit { submit(text) }
            if !text.isEmpty {
                Button {
                    text = ""
                    answer = nil
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Velvet.muted)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, text.isEmpty ? 14 : 2)
        .frame(minHeight: 54)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(focused ? Velvet.pink : Velvet.line))
    }

    // MARK: Before asking

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Try one of these")
                .font(Velvet.display(.title3, weight: .semibold))
                .foregroundStyle(.white)
            ForEach(store.askSuggestions, id: \.self) { idea in
                Button {
                    text = idea
                    submit(idea)
                } label: {
                    HStack {
                        Text(idea)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(Velvet.muted)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: After asking

    @ViewBuilder
    private func results(_ answer: AskAnswer) -> some View {
        if !answer.query.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Bijou understood")
                    .font(.caption.weight(.semibold))
                    .kerning(1)
                    .foregroundStyle(Velvet.muted)
                Text(answer.query.summary)
                    .font(.headline)
                    .foregroundStyle(BijouColor.blush)
            }
            .accessibilityElement(children: .combine)
        }

        if !answer.titleMatches.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(answer.query.isEmpty ? "Titles" : "Titles with that name")
                    .font(Velvet.display(.title3, weight: .semibold))
                    .foregroundStyle(.white)
                ForEach(answer.titleMatches) { title in
                    NavigationLink(value: title) { TitleRow(title: title) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .quickActions(for: title)
                }
            }
        }

        if !answer.picks.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Bijou's picks")
                    .font(Velvet.display(.title3, weight: .semibold))
                    .foregroundStyle(.white)
                let visible = answer.picks.filter { !store.hiddenIDs.contains($0.id) }
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, pick in
                    GemCard(title: pick.title, matchPercent: pick.matchPercent,
                            reason: pick.reasons.first ?? "", badge: index == 0 ? "Best match" : nil)
                }
            }
            followUps(answer)
        } else if answer.titleMatches.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Nothing found for that")
                    .font(Velvet.display(.title3, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Try fewer conditions, or name a genre, a mood, an actor or a title you liked.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
            }
        }

        Text("Data from TMDB. Streaming availability from JustWatch.")
            .font(.caption)
            .foregroundStyle(Velvet.muted)
    }

    private struct FollowUp: Identifiable {
        let label: String
        let change: (inout AskQuery) -> Void
        var id: String { label }
    }

    private func followUpOptions(for query: AskQuery) -> [FollowUp] {
        var options: [FollowUp] = []
        let year = Calendar.current.component(.year, from: .now)
        if query.maxRuntime.map({ $0 > 100 }) ?? true {
            options.append(FollowUp(label: "Shorter") { $0.maxRuntime = $0.type == .tv ? 35 : 100 })
        }
        if query.minYear.map({ $0 < year - 3 }) ?? true {
            options.append(FollowUp(label: "Newer") { $0.minYear = year - 3; $0.maxYear = nil })
        }
        if !query.onlyMyServices, !store.profile.serviceIDs.isEmpty {
            options.append(FollowUp(label: "Only on my services") { $0.onlyMyServices = true })
        }
        if !query.acclaimed { options.append(FollowUp(label: "Higher rated") { $0.acclaimed = true }) }
        if query.type != .movie { options.append(FollowUp(label: "Movies only") { $0.type = .movie }) }
        if query.type != .tv { options.append(FollowUp(label: "Series only") { $0.type = .tv }) }
        return options
    }

    private func followUps(_ answer: AskAnswer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Refine")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Velvet.muted)
            FlowLayout {
                if !answer.more.isEmpty {
                    Chip(label: "Three more", selected: false) { showMore() }
                }
                ForEach(followUpOptions(for: answer.query)) { option in
                    Chip(label: option.label, selected: false) {
                        var query = answer.query
                        option.change(&query)
                        refine(query)
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func submit(_ request: String) {
        let trimmed = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        focused = false
        asked = trimmed
        isThinking = true
        Task {
            let result = await store.ask(trimmed)
            guard asked == trimmed else { return }
            withAnimation(.snappy) {
                answer = result
                isThinking = false
            }
        }
    }

    private func refine(_ query: AskQuery) {
        let matches = answer?.titleMatches ?? []
        isThinking = true
        Task {
            var result = await store.answer(for: query)
            result.titleMatches = matches
            withAnimation(.snappy) {
                answer = result
                isThinking = false
            }
        }
    }

    private func showMore() {
        guard var current = answer, !current.more.isEmpty else { return }
        current.picks = Array(current.more.prefix(3))
        current.more = Array(current.more.dropFirst(3))
        withAnimation(.snappy) { answer = current }
    }
}
