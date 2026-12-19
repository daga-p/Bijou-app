import SwiftUI

@main
struct BijouApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var started = false

    var body: some View {
        Group {
            if store.tmdb == nil {
                MissingKeyView()
            } else if !store.profile.onboarded {
                if started {
                    OnboardingView(onBack: { started = false })
                } else {
                    WelcomeView { started = true }
                }
            } else {
                TabView {
                    HomeView()
                        .tabItem { Label("For you", systemImage: "sparkles.tv") }
                    SearchView()
                        .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    HistoryView()
                        .tabItem { Label("Seen", systemImage: "checkmark.circle") }
                }
            }
        }
        .tint(Velvet.pink)
        .preferredColorScheme(.dark)
    }
}

struct MissingKeyView: View {
    var body: some View {
        ContentUnavailableView {
            VStack(spacing: 16) {
                BijouTile(size: 88)
                Text("Add your TMDB key")
            }
        } description: {
            Text("Copy Config/Secrets.example.xcconfig to Config/Secrets.xcconfig, paste your TMDB API Read Access Token, then build again.")
        }
    }
}
