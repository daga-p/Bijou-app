import SwiftUI

/// Wraps children onto new lines, for chip pickers.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                let y = row.y + row.height + spacing
                rows.append(Row(y: y))
                row = rows[rows.count - 1]
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

struct Chip: View {
    let label: String
    let selected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if selected { Image(systemName: "checkmark").font(.caption.weight(.semibold)) }
                Text(label)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(selected ? Velvet.pink : Velvet.surface2, in: Capsule())
            .foregroundStyle(selected ? BijouColor.night : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PosterView: View {
    let url: URL?
    var width: CGFloat = 80
    var radius: CGFloat = 12
    var showsIcon = true

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle().fill(Velvet.surface2)
                .overlay(Image(systemName: "film").foregroundStyle(Velvet.muted).opacity(showsIcon ? 1 : 0))
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct RatingBadge: View {
    let label: String
    let value: String
    var tint: Color = .yellow

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(minWidth: 64)
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(Velvet.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct TitleRow: View {
    let title: Title
    var reasons: [String] = []
    var trending = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PosterView(url: title.posterURL(width: 185), width: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(title.name).font(.headline).lineLimit(2)
                HStack(spacing: 6) {
                    Text(title.type.label)
                    if let year = title.year { Text("· \(year)") }
                    if title.voteCount > 0 {
                        Label(String(format: "%.1f", title.voteAverage), systemImage: "star.fill")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.caption).foregroundStyle(Velvet.muted)
                PlatformTag(title: title)
                if trending {
                    Label("Trending", systemImage: "flame.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                }
                ForEach(reasons, id: \.self) { reason in
                    Text(reason).font(.caption).foregroundStyle(BijouColor.blush)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
