import SwiftUI

/// The "Velvet" look: dark, cinematic, built around the logo's night tile.
enum Velvet {
    static let ground = Color(hex: 0x100620)
    static let surface = Color(hex: 0x1F0E38)
    static let surface2 = Color(hex: 0x2D1850)
    static let muted = Color(hex: 0xC3B4D8)
    static let pink = BijouColor.pink
    static let line = Color.white.opacity(0.12)

    /// Serif display type (Fraunces in the logo; the system serif stands in).
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, design: .serif).weight(weight)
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

/// Round icon button with a small label, used for Later / Not for me / Seen / Loved it.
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
                .font(.subheadline.weight(.bold))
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

/// Long-press menu with the same quick actions, for any poster or row.
struct QuickActionsMenu: ViewModifier {
    @Environment(AppStore.self) private var store
    let title: Title

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { store.rate(title, .up) } label: { Label("Loved it", systemImage: "hand.thumbsup") }
            Button { store.rate(title, .down) } label: { Label("Not for me", systemImage: "hand.thumbsdown") }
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

/// Small tag naming the streaming platform a title is on. Pink with a tick when
/// it is one of the services the user pays for.
struct PlatformTag: View {
    @Environment(AppStore.self) private var store
    let title: Title

    var body: some View {
        ZStack {
            if let platform = store.platform(for: title) {
                HStack(spacing: 4) {
                    if platform.mine {
                        Image(systemName: "checkmark").font(.caption2.bold())
                    }
                    Text(platform.name).lineLimit(1)
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(platform.mine ? BijouColor.night : Color.white)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(platform.mine ? Velvet.pink : Velvet.surface2, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(platform.mine ? "On \(platform.name), in your plan" : "On \(platform.name)")
            }
        }
        .task(id: title.id) { await store.loadProviders(for: title) }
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

/// Section heading in the serif display face.
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(Velvet.display(.title2)).foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }
}
