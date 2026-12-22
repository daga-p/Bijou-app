import SwiftUI
import UIKit

/// The "Velvet" look: dark, cinematic, built around the logo's night tile.
enum Velvet {
    static let ground = Color(hex: 0x100620)
    static let surface = Color(hex: 0x1F0E38)
    static let surface2 = Color(hex: 0x2D1850)
    static let muted = Color(hex: 0xC3B4D8)
    static let pink = BijouColor.pink
    static let line = Color.white.opacity(0.12)

    /// Heading type, set in Manrope. There are three heading sizes in the whole app:
    /// screen title, section title and card title. Everything else uses the system font.
    /// The weight is fixed per size, so headings look the same on every screen.
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        switch style {
        case .largeTitle:
            return .custom(HeadingFont.extraBold, size: 30, relativeTo: .largeTitle)
        case .title, .title2:
            return .custom(HeadingFont.bold, size: 22, relativeTo: .title2)
        default:
            return .custom(HeadingFont.bold, size: 18, relativeTo: .headline)
        }
    }
}

/// How well a pick fits, in words. A percentage would promise more precision than Bijou has.
enum MatchLabel {
    static func text(_ percent: Int) -> String {
        percent >= 88 ? "Great match" : percent >= 76 ? "Good match" : "Worth a look"
    }

    static func short(_ percent: Int) -> String {
        percent >= 88 ? "Great" : percent >= 76 ? "Good" : "Fair"
    }
}

/// The Manrope files bundled in Resources/Fonts (listed under UIAppFonts in project.yml).
enum HeadingFont {
    static let semiBold = "Manrope-SemiBold"
    static let bold = "Manrope-Bold"
    static let extraBold = "Manrope-ExtraBold"

    /// Makes Apple's own navigation titles (Library, Settings and so on) match the headings.
    static func applyToNavigationBars() {
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: extraBold, size: 30) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
        if let small = UIFont(name: bold, size: 17) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small)]
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The big pink button.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(BijouColor.night)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Velvet.pink, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Round icon button with a small label.
struct RoundAction: View {
    let icon: String
    let label: String
    var active = false
    var size: CGFloat = 56
    var showLabel = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(active ? BijouColor.night : Color.white)
                    .frame(width: size, height: size)
                    .background(active ? Velvet.pink : Velvet.surface2, in: Circle())
                if showLabel {
                    Text(label).font(.caption.weight(.semibold)).foregroundStyle(Velvet.muted)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Thumbs up or down for one title. One tap rates it and marks it as seen.
struct ThumbButton: View {
    @Environment(AppStore.self) private var store
    let title: Title
    let rating: Rating
    /// A circle of this size; nil gives a wide rounded tile.
    var circle: CGFloat? = nil

    var body: some View {
        let on = store.rating(for: title.id) == rating
        let name = rating == .up ? "hand.thumbsup" : "hand.thumbsdown"
        let fill = on ? (rating == .up ? Velvet.pink : Color.white) : Velvet.surface2
        Button {
            withAnimation(.snappy) { store.rate(title, rating) }
        } label: {
            Group {
                if let circle {
                    Image(systemName: on ? name + ".fill" : name)
                        .frame(width: circle, height: circle)
                        .background(fill, in: Circle())
                } else {
                    Image(systemName: on ? name + ".fill" : name)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(on ? BijouColor.night : Color.white)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(rating == .up ? "Thumbs up" : "Thumbs down")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "Seen" toggle as a pill.
struct SeenPill: View {
    @Environment(AppStore.self) private var store
    let title: Title

    var body: some View {
        let seen = store.watchedIDs.contains(title.id)
        Button {
            withAnimation(.snappy) { store.toggleSeen(title) }
        } label: {
            Label("Seen", systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(seen ? BijouColor.night : Color.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(seen ? Color.white : Velvet.surface2, in: Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: seen)
        .accessibilityAddTraits(seen ? .isSelected : [])
    }
}

/// The two halves of the Library tab.
enum LibraryPart: String, CaseIterable, Identifiable {
    case toWatch = "To watch"
    case seen = "Seen"
    var id: String { rawValue }
}

/// Library: titles saved for later and titles already seen, behind one switch.
struct LibraryView: View {
    @State private var part = LibraryPart.toWatch
    var onBrowse: () -> Void = {}

    var body: some View {
        switch part {
        case .toWatch: LaterView(part: $part, onBrowse: onBrowse)
        case .seen: HistoryView(part: $part)
        }
    }
}

/// The To watch / Seen switch at the top of both halves of Library.
struct LibrarySwitch: View {
    @Binding var part: LibraryPart

    var body: some View {
        HStack(spacing: 4) {
            ForEach(LibraryPart.allCases) { option in
                let on = part == option
                Button {
                    part = option
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? BijouColor.night : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.white : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Velvet.surface, in: Capsule())
    }
}

/// "Later" toggle as a pill.
struct LaterPill: View {
    @Environment(AppStore.self) private var store
    let title: Title

    var body: some View {
        let saved = store.isInWatchlist(title)
        Button {
            withAnimation(.snappy) { store.toggleWatchlist(title) }
        } label: {
            Label("Later", systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(saved ? BijouColor.night : Color.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(saved ? Color.white : Velvet.surface2, in: Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: saved)
        .accessibilityAddTraits(saved ? .isSelected : [])
    }
}

/// Long-press menu with the same quick actions, for any poster or row.
struct QuickActionsMenu: ViewModifier {
    @Environment(AppStore.self) private var store
    let title: Title

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { store.rate(title, .up) } label: { Label("Loved it", systemImage: "hand.thumbsup") }
            Button {
                // Unlike the thumb on a pick, this one says the title was watched.
                if !store.watchedIDs.contains(title.id) { store.markWatched(title) }
                if store.rating(for: title.id) != .down { store.rate(title, .down) }
            } label: { Label("Seen it, didn't like it", systemImage: "hand.thumbsdown") }
            Button { store.hide(title) } label: { Label("Not for me (hide)", systemImage: "eye.slash") }
            Button { store.toggleSeen(title) } label: {
                Label(store.watchedIDs.contains(title.id) ? "Mark as not seen" : "Seen", systemImage: "checkmark")
            }
            Button { store.toggleWatchlist(title) } label: {
                Label(store.isInWatchlist(title) ? "Remove from Later" : "Save for later", systemImage: "bookmark")
            }
        }
    }
}

extension View {
    func quickActions(for title: Title) -> some View { modifier(QuickActionsMenu(title: title)) }
}

/// Small "where to watch" tag, shown on every title. Pink with a tick when the title is on
/// one of the services the user pays for; otherwise the platform, "Rent or buy" or
/// "Not streaming".
struct PlatformTag: View {
    @Environment(AppStore.self) private var store
    let title: Title

    var body: some View {
        let state = store.availability(for: title)
        let mine = state == .streaming(name: label(state), mine: true)
        HStack(spacing: 4) {
            if mine {
                Image(systemName: "checkmark").font(.caption.weight(.semibold))
            }
            Text(label(state)).lineLimit(1)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(mine ? BijouColor.night : Color.white.opacity(isKnownPlatform(state) ? 1 : 0.75))
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(mine ? Velvet.pink : Velvet.surface2, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(state))
        .task(id: title.id) { await store.loadProviders(for: title) }
    }

    private func label(_ state: AppStore.Availability) -> String {
        switch state {
        case .loading: "Checking…"
        case .streaming(let name, _): name
        case .rentOrBuy: "Rent or buy"
        case .notStreaming: "Not streaming"
        }
    }

    private func isKnownPlatform(_ state: AppStore.Availability) -> Bool {
        if case .streaming = state { true } else { false }
    }

    private func spoken(_ state: AppStore.Availability) -> String {
        switch state {
        case .loading: "Checking where to watch"
        case .streaming(let name, let mine): mine ? "On \(name), in your plan" : "On \(name)"
        case .rentOrBuy: "Available to rent or buy"
        case .notStreaming: "Not streaming in your country"
        }
    }
}

/// Poster that fills the width it is given, for grids.
struct FlexPoster: View {
    let url: URL?
    var radius: CGFloat = 14

    var body: some View {
        Velvet.surface2
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Velvet.muted)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Velvet.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Section heading.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(Velvet.display(.title2)).foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A quieter button for the second choice on a screen.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Velvet.surface2, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A pick with its reason, platform and quick actions. Used by Prism and Ask Bijou.
struct GemCard: View {
    @Environment(AppStore.self) private var store
    let title: Title
    let matchPercent: Int
    let reason: String
    var badge: String? = nil

    private var meta: String {
        var parts = [MatchLabel.text(matchPercent), title.type.label]
        if let year = title.year { parts.append(year) }
        if title.voteCount > 0 { parts.append(String(format: "★ %.1f", title.voteAverage)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            NavigationLink(value: title) {
                PosterView(url: title.posterURL(width: 185), width: 92)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                NavigationLink(value: title) {
                    VStack(alignment: .leading, spacing: 5) {
                        if let badge {
                            Text(badge)
                                .font(.caption.weight(.semibold))
                                .kerning(0.6)
                                .foregroundStyle(BijouColor.night)
                                .padding(.horizontal, 8)
                                .frame(height: 20)
                                .background(Velvet.pink, in: Capsule())
                        }
                        Text(title.name).font(.headline).foregroundStyle(.white).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(meta).font(.caption).foregroundStyle(Velvet.muted)
                        Text(reason).font(.caption).foregroundStyle(BijouColor.blush).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        PlatformTag(title: title)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                HStack(spacing: 8) {
                    LaterPill(title: title)

                    Button {
                        withAnimation(.snappy) { store.hide(title) }
                    } label: {
                        Image(systemName: "eye.slash")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Velvet.surface2, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Not for me")
                }
            }
            .frame(minHeight: 138)
        }
        .padding(12)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .quickActions(for: title)
    }
}

/// Confirms "Seen" or a thumb, offers the thumbs, and lets the user take it back.
struct SeenUndoBar: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            if let undo = store.lastSeen {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").foregroundStyle(Velvet.muted).accessibilityHidden(true)
                    Text("Seen: \(undo.title.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    ThumbButton(title: undo.title, rating: .down, circle: 40)
                    ThumbButton(title: undo.title, rating: .up, circle: 40)
                    Button("Undo") {
                        withAnimation(.snappy) { store.undoSeen() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Velvet.pink)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .frame(minHeight: 52)
                .background(Velvet.surface2, in: Capsule())
                .overlay(Capsule().strokeBorder(Velvet.line))
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: undo.title.id) {
                    try? await Task.sleep(for: .seconds(7))
                    guard !Task.isCancelled else { return }
                    withAnimation(.snappy) { store.lastSeen = nil }
                }
            }
        }
        .animation(.snappy, value: store.lastSeen?.title.id)
    }
}

/// Confirms "Not for me" and lets the user take it back for a few seconds.
struct UndoBar: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            if let undo = store.lastHidden {
                HStack(spacing: 12) {
                    Image(systemName: "eye.slash").foregroundStyle(Velvet.muted).accessibilityHidden(true)
                    Text("Hidden: \(undo.title.name)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Undo") {
                        withAnimation(.snappy) { store.unhide(undo.title) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Velvet.pink)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .frame(minHeight: 52)
                .background(Velvet.surface2, in: Capsule())
                .overlay(Capsule().strokeBorder(Velvet.line))
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: undo.title.id) {
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    withAnimation(.snappy) { store.lastHidden = nil }
                }
            }
        }
        .animation(.snappy, value: store.lastHidden?.title.id)
    }
}
