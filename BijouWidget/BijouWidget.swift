import WidgetKit
import SwiftUI
import UIKit
import CoreText

/// Bijou's home-screen widget: tonight's picks, with where to watch.
/// It only reads what the app saved in the shared folder (see `WidgetShared`),
/// so it never uses the network and works offline.
@main
struct BijouWidgetBundle: WidgetBundle {
    var body: some Widget {
        BijouPicksWidget()
    }
}

struct BijouPicksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShared.kind, provider: PicksProvider()) { entry in
            PicksWidgetView(entry: entry)
        }
        .configurationDisplayName("Tonight's picks")
        .description("Your best picks from Bijou and where to watch them.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

// MARK: - Timeline

struct PicksEntry: TimelineEntry {
    let date: Date
    /// Best first. The small and medium sizes show the first one, the large size the first three.
    let picks: [WidgetPick]
}

struct PicksProvider: TimelineProvider {
    /// A new pick takes the lead every three hours.
    private static let turn: TimeInterval = 3 * 60 * 60

    func placeholder(in context: Context) -> PicksEntry {
        PicksEntry(date: .now, picks: WidgetSample.picks)
    }

    func getSnapshot(in context: Context, completion: @escaping (PicksEntry) -> Void) {
        let saved = WidgetShared.read()?.picks ?? []
        // The widget gallery shows sample picks until the app has saved real ones.
        completion(PicksEntry(date: .now, picks: saved.isEmpty && context.isPreview ? WidgetSample.picks : saved))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PicksEntry>) -> Void) {
        let picks = WidgetShared.read()?.picks ?? []
        let now = Date.now
        guard picks.count > 1 else {
            // Nothing to rotate. The app reloads the widget as soon as it has picks.
            let later = now.addingTimeInterval(6 * 60 * 60)
            completion(Timeline(entries: [PicksEntry(date: now, picks: picks)], policy: .after(later)))
            return
        }
        // Two days of entries; after that the list starts again from the top.
        let entries = (0..<16).map { step in
            PicksEntry(date: now.addingTimeInterval(Double(step) * Self.turn),
                       picks: WidgetShared.rotated(picks, step: step))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

/// Made-up picks for the widget gallery and the loading state. No posters, and ids that open nothing.
enum WidgetSample {
    static let picks: [WidgetPick] = [
        WidgetPick(type: "tv", tmdbID: -1, name: "The Glass Hour", year: "2026", kind: "Series", match: "Great match",
                   platform: "Netflix", onMyServices: true, reason: "Because you liked a slow-burn mystery", poster: nil),
        WidgetPick(type: "movie", tmdbID: -2, name: "Late Train to Lisbon", year: "2025", kind: "Movie", match: "Good match",
                   platform: "Prime Video", onMyServices: false, reason: "Trending this week", poster: nil),
        WidgetPick(type: "tv", tmdbID: -3, name: "Small Fires", year: "2026", kind: "Series", match: "Good match",
                   platform: "Max", onMyServices: true, reason: "Popular in Drama", poster: nil),
    ]
}

// MARK: - Look

/// The Velvet colours and the heading font, as far as the widget needs them.
enum WidgetLook {
    static let ground = Color(red: 0x10 / 255, green: 0x06 / 255, blue: 0x20 / 255)
    static let surface = Color(red: 0x2D / 255, green: 0x18 / 255, blue: 0x50 / 255)
    static let muted = Color(red: 0xC3 / 255, green: 0xB4 / 255, blue: 0xD8 / 255)

    /// Manrope is not available to a widget until it is registered. Done once.
    private static let fontsReady: Bool = {
        for name in ["Manrope-Bold", "Manrope-ExtraBold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        return true
    }()

    /// If the font file is missing, iOS falls back to its own font.
    static func heading(_ size: CGFloat) -> Font {
        _ = fontsReady
        return .custom("Manrope-Bold", size: size)
    }

    static func poster(for pick: WidgetPick) -> UIImage? {
        guard let name = pick.poster, let url = WidgetShared.posterURL(named: name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

private extension Image {
    /// Keeps posters in full colour when the home screen is set to tinted icons (iOS 18 and later).
    @ViewBuilder
    func keepingColour() -> some View {
        if #available(iOSApplicationExtension 18.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}

/// A poster with rounded corners, or the Bijou mark when there is no picture.
struct WidgetPoster: View {
    let pick: WidgetPick
    var corner: CGFloat = 10

    var body: some View {
        WidgetLook.surface
            .overlay {
                if let image = WidgetLook.poster(for: pick) {
                    Image(uiImage: image)
                        .resizable()
                        .keepingColour()
                        .scaledToFill()
                } else {
                    BijouMark().padding(10)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Where to watch. Pink when it is one of the user's own services.
struct PlatformChip: View {
    let pick: WidgetPick

    var body: some View {
        if let platform = pick.platform, !platform.isEmpty {
            Text(platform)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(pick.onMyServices ? BijouColor.night : Color.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(pick.onMyServices ? BijouColor.pink : Color.white.opacity(0.2), in: Capsule())
        }
    }
}

// MARK: - Views

struct PicksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PicksEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            LockScreenPick(pick: entry.picks.first)
                .containerBackground(for: .widget) { Color.clear }
        case .systemLarge:
            content { _ in LargePicks(picks: Array(entry.picks.prefix(3))) }
                .containerBackground(for: .widget) { WidgetBackdrop() }
        case .systemMedium:
            content { pick in MediumPick(pick: pick) }
                .widgetURL(entry.picks.first.map(WidgetShared.link(for:)))
                .containerBackground(for: .widget) { WidgetBackdrop() }
        default:
            content { pick in SmallPick(pick: pick) }
                .widgetURL(entry.picks.first.map(WidgetShared.link(for:)))
                .containerBackground(for: .widget) { SmallBackdrop(pick: entry.picks.first) }
        }
    }

    /// The given view when there is a pick, the "open Bijou" note when there is none.
    @ViewBuilder
    private func content<V: View>(@ViewBuilder _ view: (WidgetPick) -> V) -> some View {
        if let pick = entry.picks.first {
            view(pick)
        } else {
            EmptyPicks()
        }
    }
}

struct WidgetBackdrop: View {
    var body: some View {
        LinearGradient(colors: [WidgetLook.surface, WidgetLook.ground], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The small size: the poster fills the widget, darkened at the bottom so the name stays readable.
struct SmallBackdrop: View {
    let pick: WidgetPick?

    var body: some View {
        ZStack {
            WidgetBackdrop()
            if let pick, let image = WidgetLook.poster(for: pick) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                LinearGradient(colors: [.clear, WidgetLook.ground.opacity(0.55), WidgetLook.ground.opacity(0.95)],
                               startPoint: .center, endPoint: .bottom)
            }
        }
    }
}

struct SmallPick: View {
    let pick: WidgetPick

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            BijouMark().frame(width: 20, height: 20)
            Spacer(minLength: 0)
            PlatformChip(pick: pick)
            Text(pick.name)
                .font(WidgetLook.heading(15))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken(pick))
    }
}

struct MediumPick: View {
    let pick: WidgetPick

    var body: some View {
        HStack(spacing: 14) {
            WidgetPoster(pick: pick)
                .aspectRatio(2 / 3, contentMode: .fit)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    BijouMark().frame(width: 13, height: 13)
                    Text("TONIGHT'S PICK")
                        .font(.caption2.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(BijouColor.pink)
                }
                Text(pick.name)
                    .font(WidgetLook.heading(17))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Text(pick.meta + " · " + pick.match)
                    .font(.caption)
                    .foregroundStyle(WidgetLook.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let reason = pick.reason {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(WidgetLook.muted)
                        .lineLimit(2)
                }
                PlatformChip(pick: pick)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken(pick))
    }
}

struct LargePicks: View {
    let picks: [WidgetPick]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tonight's picks")
                    .font(WidgetLook.heading(18))
                    .foregroundStyle(.white)
                Spacer()
                BijouMark().frame(width: 22, height: 22)
            }
            ForEach(picks) { pick in
                Link(destination: WidgetShared.link(for: pick)) {
                    HStack(spacing: 12) {
                        WidgetPoster(pick: pick, corner: 8)
                            .frame(width: 54, height: 81)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pick.name)
                                .font(WidgetLook.heading(15))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(pick.meta + " · " + pick.match)
                                .font(.caption)
                                .foregroundStyle(WidgetLook.muted)
                                .lineLimit(1)
                            if let reason = pick.reason {
                                Text(reason)
                                    .font(.caption2)
                                    .foregroundStyle(WidgetLook.muted)
                                    .lineLimit(1)
                            }
                            PlatformChip(pick: pick)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(spoken(pick))
            }
            Spacer(minLength: 0)
        }
    }
}

/// The lock-screen size: text only.
struct LockScreenPick: View {
    let pick: WidgetPick?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Tonight's pick")
                .font(.caption2.weight(.semibold))
                .widgetAccentable()
            Text(pick?.name ?? "Open Bijou")
                .font(.headline)
                .lineLimit(1)
            Text(pick.map { $0.platform ?? $0.meta } ?? "Your picks will show here")
                .font(.caption)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(pick.map(WidgetShared.link(for:)))
    }
}

/// Shown until the app has saved its first picks.
struct EmptyPicks: View {
    var body: some View {
        VStack(spacing: 8) {
            BijouMark().frame(width: 36, height: 36)
            Text("Open Bijou to see tonight's picks")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What VoiceOver reads for one pick.
private func spoken(_ pick: WidgetPick) -> String {
    var parts = [pick.name, pick.meta, pick.match]
    if let platform = pick.platform { parts.append("on \(platform)") }
    return parts.filter { !$0.isEmpty }.joined(separator: ", ")
}
