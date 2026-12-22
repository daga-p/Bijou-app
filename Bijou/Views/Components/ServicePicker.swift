import SwiftUI

/// Chips for the streaming services on offer in the user's country: the most popular
/// first, the rest behind "Show more". Used in onboarding and in Settings.
struct ServicePicker: View {
    @Environment(AppStore.self) private var store
    @State private var showsAll = false

    private static let shortCount = 10

    private var hasMore: Bool { store.services.count > Self.shortCount + 2 }

    private var visible: [StreamingService] {
        let all = store.services
        let chosen = store.profile.serviceIDs
        let listed = Set(all.map(\.id))
        // Services chosen earlier that this country does not list stay visible, so they can be removed.
        let elsewhere = chosen.filter { !listed.contains($0) }.sorted().map { store.service(for: $0) }
        guard hasMore, !showsAll else { return all + elsewhere }
        let rest = all.dropFirst(Self.shortCount).filter { chosen.contains($0.id) }
        return Array(all.prefix(Self.shortCount)) + rest + elsewhere
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout {
                ForEach(visible) { service in
                    Chip(label: service.name, selected: store.profile.serviceIDs.contains(service.id)) {
                        store.toggleService(service)
                    }
                }
            }
            if hasMore {
                Button {
                    withAnimation { showsAll.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(showsAll ? "Show fewer" : "Show more")
                        Image(systemName: showsAll ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Velvet.pink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: store.profile.region) {
            showsAll = false
            await store.loadServices()
        }
    }
}
