import SwiftUI

/// First screen: a wall of posters, one promise, one button.
struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    var onStart: () -> Void
    @State private var posters: [Title] = []

    var body: some View {
        ZStack(alignment: .bottom) {
            Velvet.ground.ignoresSafeArea()
            PosterWall(titles: posters).ignoresSafeArea()
            LinearGradient(
                stops: [
                    .init(color: Velvet.ground.opacity(0.25), location: 0),
                    .init(color: Velvet.ground.opacity(0.6), location: 0.32),
                    .init(color: Velvet.ground, location: 0.56),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                BijouLogo(size: 30)
                    .foregroundStyle(.white)
                    .padding(.bottom, 6)
                Text("Your next favourite, found.")
                    .font(Velvet.display(.largeTitle))
                    .foregroundStyle(.white)
                Text("Tell Bijou what you love and get picks worth your evening, across every service you pay for.")
                    .font(.body)
                    .foregroundStyle(Velvet.muted)
                    .padding(.bottom, 14)
                Button(action: onStart) {
                    Label("Get started", systemImage: "arrow.right")
                        .labelStyle(TrailingIconLabelStyle())
                }
                .buttonStyle(PrimaryButtonStyle())
                Text("Takes about a minute. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(Velvet.muted)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
        .task {
            if posters.isEmpty { posters = (try? await store.tmdb?.trending()) ?? [] }
        }
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.title
            configuration.icon
        }
    }
}

/// Three staggered columns of posters behind the welcome text.
private struct PosterWall: View {
    let titles: [Title]
    private let offsets: [CGFloat] = [-50, -110, -20]

    var body: some View {
        GeometryReader { geo in
            let width = max((geo.size.width - 36) / 3, 60)
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<3, id: \.self) { column in
                    VStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { row in
                            PosterView(url: posterURL(column * 3 + row), width: width, radius: 14, showsIcon: false)
                        }
                    }
                    .offset(y: offsets[column])
                }
            }
            .padding(.horizontal, 6)
        }
        .accessibilityHidden(true)
    }

    private func posterURL(_ index: Int) -> URL? {
        index < titles.count ? titles[index].posterURL() : nil
    }
}
