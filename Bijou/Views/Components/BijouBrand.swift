import SwiftUI

/// Bijou brand colours, from the "Play Cut" logo.
enum BijouColor {
    static let night = Color(red: 0x1C / 255, green: 0x0B / 255, blue: 0x33 / 255)
    static let violet = Color(red: 0x7B / 255, green: 0x2F / 255, blue: 0xF7 / 255)
    static let pink = Color(red: 0xFF / 255, green: 0x5C / 255, blue: 0xB0 / 255)
    static let blush = Color(red: 0xFF / 255, green: 0xB3 / 255, blue: 0xD9 / 255)
    static let orchid = Color(red: 0xF0 / 255, green: 0x6C / 255, blue: 0xBE / 255)
    static let magenta = Color(red: 0xC1 / 255, green: 0x3B / 255, blue: 0xD9 / 255)
}

/// The Bijou mark: a play button cut like a jewel. Drawn in a 100×100 space.
struct BijouMark: View {
    var body: some View {
        ZStack {
            Facet(points: [(28, 14), (40, 34), (40, 66), (28, 86)]).fill(BijouColor.pink)
            Facet(points: [(28, 14), (92, 50), (68, 50), (40, 34)]).fill(BijouColor.blush)
            Facet(points: [(28, 86), (40, 66), (68, 50), (92, 50)]).fill(BijouColor.violet)
            Facet(points: [(40, 34), (68, 50), (40, 50)]).fill(BijouColor.orchid)
            Facet(points: [(40, 50), (68, 50), (40, 66)]).fill(BijouColor.magenta)
        }
        .clipShape(PlayOutline())
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private struct Facet: Shape {
        let points: [(CGFloat, CGFloat)]
        func path(in rect: CGRect) -> Path {
            let s = min(rect.width, rect.height) / 100
            var p = Path()
            for (i, pt) in points.enumerated() {
                let point = CGPoint(x: rect.minX + pt.0 * s, y: rect.minY + pt.1 * s)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
            return p
        }
    }

    /// Rounded play triangle: M28,22 Q28,14 34.98,17.92 L85.02,46.08 Q92,50 85.02,53.92 L34.98,82.08 Q28,86 28,78 Z
    private struct PlayOutline: Shape {
        func path(in rect: CGRect) -> Path {
            let s = min(rect.width, rect.height) / 100
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var p = Path()
            p.move(to: pt(28, 22))
            p.addQuadCurve(to: pt(34.98, 17.92), control: pt(28, 14))
            p.addLine(to: pt(85.02, 46.08))
            p.addQuadCurve(to: pt(85.02, 53.92), control: pt(92, 50))
            p.addLine(to: pt(34.98, 82.08))
            p.addQuadCurve(to: pt(28, 78), control: pt(28, 86))
            p.closeSubpath()
            return p
        }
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
            .overlay(BijouMark().padding(size * 0.125))
            .accessibilityHidden(true)
    }
}
