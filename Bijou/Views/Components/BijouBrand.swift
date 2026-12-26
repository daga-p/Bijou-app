import SwiftUI

/// Bijou brand colours, shared by the logo and the app.
enum BijouColor {
    static let night = Color(red: 0x1C / 255, green: 0x0B / 255, blue: 0x33 / 255)
    static let violet = Color(red: 0x7B / 255, green: 0x2F / 255, blue: 0xF7 / 255)
    static let pink = Color(red: 0xFF / 255, green: 0x5C / 255, blue: 0xB0 / 255)
    static let blush = Color(red: 0xFF / 255, green: 0xB3 / 255, blue: 0xD9 / 255)
    static let orchid = Color(red: 0xF0 / 255, green: 0x6C / 255, blue: 0xBE / 255)
    static let magenta = Color(red: 0xC1 / 255, green: 0x3B / 255, blue: 0xD9 / 255)
}

/// The Bijou mark: a unicorn head cut in flat facets like a jewel.
/// The picture lives in `Bijou/Shared/Brand.xcassets`, which the app and the widget both include.
struct BijouMark: View {
    var body: some View {
        Image("BijouMark")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// Mark plus the "Bijou" wordmark (Fraunces in the logo; the system serif stands in).
struct BijouLogo: View {
    var size: CGFloat = 32

    var body: some View {
        HStack(spacing: size * 0.15) {
            BijouMark().frame(width: size * 1.05, height: size * 1.05)
            Text("Bijou")
                .font(.system(size: size, weight: .semibold, design: .serif))
                .tracking(-0.015 * size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bijou")
    }
}

/// Dark app-icon tile with the mark, for splash and empty states.
struct BijouTile: View {
    var size: CGFloat = 96

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(BijouColor.night)
            .frame(width: size, height: size)
            .overlay(BijouMark().padding(size * 0.14))
            .accessibilityHidden(true)
    }
}
