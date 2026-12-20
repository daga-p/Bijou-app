import SwiftUI
import CoreImage.CIFilterBuiltins

/// Watch Together: two people swipe the same cards, Bijou shows what both want.
struct DuetView: View {
    @Environment(AppStore.self) private var store

    private enum Phase: Equatable {
        case setup, loading, first, handover, invite, second, results
    }

    private enum Mode { case passThePhone, invite, guest }

    @State private var phase = Phase.setup
    @State private var mode = Mode.passThePhone
    @State private var type: MediaType? = nil
    @State private var deck: [Title] = []
    @State private var firstLikes: Set<TitleID> = []
    @State private var secondLikes: Set<TitleID> = []
    @State private var joinCode = ""
    @State private var joinError: String?
    @State private var showJoin = false

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .setup: setup
                case .loading: loading
                case .first:
                    SwipeDeck(titles: deck, heading: mode == .invite ? "Your turn" : "First person") { likes in
                        firstLikes = likes
                        withAnimation(.snappy) { phase = mode == .invite ? .invite : .handover }
                    }
                case .handover: handover
                case .invite: inviteScreen
                case .second:
                    SwipeDeck(titles: deck, heading: mode == .guest ? "Your turn" : "Second person") { likes in
                        secondLikes = likes
                        withAnimation(.snappy) { phase = .results }
                    }
                case .results: results
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Velvet.ground.ignoresSafeArea())
            .navigationTitle("Watch Together")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .toolbar {
                if phase != .setup {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Start over") { reset() }
                    }
                }
            }
            .sheet(isPresented: $showJoin) { joinSheet }
            .onAppear { openPendingInvite() }
            .onChange(of: store.pendingDuetInvite) { openPendingInvite() }
        }
    }

    // MARK: Setup

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Two people, one choice")
                        .font(Velvet.display(.largeTitle, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("You each swipe through the same 15 titles. Bijou shows the ones you both want to watch.")
                        .font(.subheadline)
                        .foregroundStyle(Velvet.muted)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("What are you choosing?")
                        .font(Velvet.display(.title3, weight: .semibold))
                        .foregroundStyle(.white)
                    HStack(spacing: 8) {
                        typeChip("Anything", nil)
                        typeChip("Movies", .movie)
                        typeChip("Series", .tv)
                    }
                }

                VStack(spacing: 12) {
                    Button {
                        start(.passThePhone)
                    } label: {
                        Label("Pass the phone", systemImage: "iphone")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button {
                        start(.invite)
                    } label: {
                        Label("Invite by code", systemImage: "qrcode")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button {
                        joinError = nil
                        showJoin = true
                    } label: {
                        Text("I have a code")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Velvet.pink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }

                Text("No account needed. Your choices stay on your phones.")
                    .font(.footnote)
                    .foregroundStyle(Velvet.muted)
            }
            .padding(24)
        }
    }

    private func typeChip(_ label: String, _ value: MediaType?) -> some View {
        let on = type == value
        return Button {
            withAnimation(.snappy) { type = value }
        } label: {
            Text(label)
                .font(.subheadline.weight(on ? .bold : .semibold))
                .foregroundStyle(on ? BijouColor.night : Color.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(on ? Color.white : Velvet.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var loading: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Dealing the cards…").font(.subheadline).foregroundStyle(Velvet.muted)
        }
    }

    // MARK: Between turns

    private var handover: some View {
        VStack(spacing: 20) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Velvet.pink)
                .accessibilityHidden(true)
            Text("Pass the phone")
                .font(Velvet.display(.largeTitle, weight: .semibold))
                .foregroundStyle(.white)
            Text("Your choices are hidden. The next person sees the same titles and swipes for themselves.")
                .font(.subheadline)
                .foregroundStyle(Velvet.muted)
                .multilineTextAlignment(.center)
            Button("I'm ready") {
                withAnimation(.snappy) { phase = .second }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.top, 8)
        }
        .padding(32)
    }

    private var inviteScreen: some View {
        let invite = DuetInvite(deck: deck.map(\.id), likes: firstLikes)
        let code = DuetCodec.encode(invite)
        return ScrollView {
            VStack(spacing: 20) {
                Text("Now invite your partner")
                    .font(Velvet.display(.title, weight: .semibold))
                    .foregroundStyle(.white)
                Text("They scan this with their iPhone camera, or you send them the code. They need Bijou too.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
                    .multilineTextAlignment(.center)

                if let url = DuetCodec.url(for: invite), let image = QRCode.image(for: url.absoluteString) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 220, height: 220)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .accessibilityLabel("QR code with your Watch Together invite")
                }

                ShareLink(item: "Pick something to watch with me on Bijou. Open Bijou, tap Together, then \"I have a code\" and paste this whole message.\n\n\(code)") {
                    Label("Send the code", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())

                Text("Your partner sees the matches as soon as they finish, and can send them back to you.")
                    .font(.footnote)
                    .foregroundStyle(Velvet.muted)
                    .multilineTextAlignment(.center)

                Button("Done") { reset() }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(24)
        }
    }

    private var joinSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Paste the message your partner sent you.")
                    .font(.subheadline)
                    .foregroundStyle(Velvet.muted)
                TextField("BIJOU-TOGETHER-…", text: $joinCode, axis: .vertical)
                    .lineLimit(3...6)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(14)
                    .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                PasteButton(payloadType: String.self) { strings in
                    joinCode = strings.first ?? ""
                }
                if let joinError {
                    Text(joinError).font(.footnote).foregroundStyle(.orange)
                }
                Button("Join") {
                    if let invite = DuetCodec.decode(joinCode) {
                        showJoin = false
                        join(invite)
                    } else {
                        joinError = "That doesn't look like a Watch Together code. Paste the whole message and try again."
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(joinCode.isEmpty)
                Spacer()
            }
            .padding(24)
            .background(Velvet.ground.ignoresSafeArea())
            .navigationTitle("Join Watch Together")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { showJoin = false } }
        }
        .tint(Velvet.pink)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    // MARK: Results

    private var results: some View {
        let matches = DuetMatcher.matches(deck: deck, first: firstLikes, second: secondLikes)
        let close = DuetMatcher.closeCalls(deck: deck, first: firstLikes, second: secondLikes)
        let shownTitles = matches.isEmpty ? Array(close.prefix(3)) : matches
        let headline: String = matches.isEmpty ? "No match this round"
            : (matches.count == 1 ? "It's a match" : "\(matches.count) matches")
        let detail: String
        if !matches.isEmpty {
            detail = "You both want to watch \(matches.count == 1 ? "this" : "these"). The first is your best bet."
        } else if close.isEmpty {
            detail = "Neither of you picked anything. Try another round."
        } else {
            detail = "These came closest: one of you wanted each of them."
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(headline)
                        .font(Velvet.display(.largeTitle, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Velvet.muted)
                }

                ForEach(Array(shownTitles.enumerated()), id: \.element.id) { index, title in
                    NavigationLink(value: title) {
                        DuetResultRow(title: title, best: index == 0 && !matches.isEmpty)
                    }
                    .buttonStyle(.plain)
                }

                if !matches.isEmpty {
                    ShareLink(item: "We matched on Bijou Watch Together: " + matches.map(\.name).joined(separator: ", ")) {
                        Label("Send the result", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Button("Play another round") { reset() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(24)
        }
        .sensoryFeedback(.success, trigger: phase == .results)
    }

    // MARK: Actions

    private func start(_ newMode: Mode) {
        mode = newMode
        firstLikes = []
        secondLikes = []
        phase = .loading
        Task {
            deck = await store.duetDeck(type: type)
            withAnimation(.snappy) { phase = deck.isEmpty ? .setup : .first }
        }
    }

    private func join(_ invite: DuetInvite) {
        mode = .guest
        firstLikes = invite.likes
        secondLikes = []
        phase = .loading
        Task {
            deck = await store.titles(for: invite)
            withAnimation(.snappy) { phase = deck.isEmpty ? .setup : .second }
        }
    }

    private func openPendingInvite() {
        guard let text = store.pendingDuetInvite else { return }
        store.pendingDuetInvite = nil
        if let invite = DuetCodec.decode(text) { join(invite) }
    }

    private func reset() {
        withAnimation(.snappy) { phase = .setup }
        deck = []
        firstLikes = []
        secondLikes = []
        joinCode = ""
    }
}

private struct DuetResultRow: View {
    let title: Title
    let best: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            PosterView(url: title.posterURL(width: 185), width: 84)
            VStack(alignment: .leading, spacing: 6) {
                if best {
                    Text("Best bet")
                        .font(.caption.weight(.semibold))
                        .kerning(0.6)
                        .foregroundStyle(BijouColor.night)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Velvet.pink, in: Capsule())
                }
                Text(title.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text([title.type.label, title.year, title.voteCount > 0 ? String(format: "★ %.1f", title.voteAverage) : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Velvet.muted)
                PlatformTag(title: title)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(Velvet.muted).padding(.top, 4)
        }
        .padding(12)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// One person's turn: a stack of cards to swipe, with buttons that do the same.
struct SwipeDeck: View {
    let titles: [Title]
    let heading: String
    let onFinish: (Set<TitleID>) -> Void

    @State private var index = 0
    @State private var likes: Set<TitleID> = []
    @State private var drag: CGSize = .zero
    @State private var haptic = 0

    private let threshold: CGFloat = 100

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                HStack {
                    Text(heading).font(.headline).foregroundStyle(.white)
                    Spacer()
                    Text("\(min(index + 1, titles.count)) of \(titles.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Velvet.muted)
                }
                ProgressView(value: Double(index), total: Double(max(titles.count, 1)))
                    .tint(Velvet.pink)
            }
            .padding(.horizontal, 24)

            ZStack {
                if index + 1 < titles.count {
                    SwipeCard(title: titles[index + 1], verdict: 0)
                        .scaleEffect(0.95)
                        .opacity(0.6)
                        .accessibilityHidden(true)
                }
                if index < titles.count {
                    SwipeCard(title: titles[index], verdict: drag.width / threshold)
                        .offset(x: drag.width, y: drag.height * 0.2)
                        .rotationEffect(.degrees(Double(drag.width / 22)))
                        .gesture(
                            DragGesture()
                                .onChanged { drag = $0.translation }
                                .onEnded { value in
                                    if value.translation.width > threshold {
                                        decide(true)
                                    } else if value.translation.width < -threshold {
                                        decide(false)
                                    } else {
                                        withAnimation(.spring(duration: 0.3)) { drag = .zero }
                                    }
                                }
                        )
                        .id(titles[index].id)
                        .accessibilityAction(named: "I'd watch it") { decide(true) }
                        .accessibilityAction(named: "Skip") { decide(false) }
                }
            }
            .padding(.horizontal, 24)
            .frame(maxHeight: .infinity)

            Text("Swipe right if you'd watch it, left to skip")
                .font(.footnote)
                .foregroundStyle(Velvet.muted)

            HStack(spacing: 20) {
                RoundAction(icon: "xmark", label: "Skip", size: 64) { decide(false) }
                RoundAction(icon: "arrow.uturn.backward", label: "Undo", size: 48) { undo() }
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.4 : 1)
                RoundAction(icon: "heart.fill", label: "I'd watch it", active: true, size: 64) { decide(true) }
            }
            .padding(.bottom, 12)
        }
        .padding(.top, 12)
        .sensoryFeedback(.impact(weight: .light), trigger: haptic)
    }

    private func decide(_ like: Bool) {
        guard index < titles.count else { return }
        let id = titles[index].id
        if like { likes.insert(id) } else { likes.remove(id) }
        haptic += 1
        withAnimation(.easeOut(duration: 0.22)) {
            drag = CGSize(width: like ? 500 : -500, height: 0)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            drag = .zero
            index += 1
            if index >= titles.count { onFinish(likes) }
        }
    }

    private func undo() {
        guard index > 0 else { return }
        withAnimation(.snappy) {
            index -= 1
            drag = .zero
        }
        likes.remove(titles[index].id)
    }
}

private struct SwipeCard: View {
    let title: Title
    /// -1 (skip) to 1 (want), from how far the card is dragged.
    let verdict: CGFloat

    var body: some View {
        Velvet.surface
            .overlay {
                AsyncImage(url: title.posterURL(width: 500)) {
                    $0.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
            .overlay {
                LinearGradient(colors: [.clear, Velvet.ground.opacity(0.95)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title.name)
                        .font(Velvet.display(.title, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text([title.type.label, title.year, title.voteCount > 0 ? String(format: "★ %.1f", title.voteAverage) : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.white)
                    PlatformTag(title: title)
                    if !title.overview.isEmpty {
                        Text(title.overview)
                            .font(.footnote)
                            .foregroundStyle(Velvet.muted)
                            .lineLimit(3)
                    }
                }
                .padding(18)
            }
            .overlay(alignment: .top) {
                HStack {
                    stamp("SKIP", color: .white).opacity(Double(max(0, min(1, -verdict))))
                    Spacer()
                    stamp("WATCH", color: Velvet.pink).opacity(Double(max(0, min(1, verdict))))
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Velvet.line))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title.name), \(title.type.label)")
    }

    private func stamp(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.headline.weight(.bold))
            .kerning(1.2)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Velvet.ground.opacity(0.85), in: Capsule())
            .overlay(Capsule().strokeBorder(color, lineWidth: 2))
    }
}

enum QRCode {
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cgImage = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
