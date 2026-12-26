import SwiftUI
import BackgroundTasks

@main
struct BijouApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        HeadingFont.applyToNavigationBars()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background {
                scheduleEpisodeCheck()
                // Thumbs, Seen and Later change the picks: hand the widget the new list.
                Task { await store.updateWidget() }
            }
            // Back in front after a few hours: load today's trending titles and picks.
            if scenePhase == .active { Task { await store.refreshIfStale() } }
        }
        // Wakes up about once a day to look for new episode dates and schedule their alerts.
        .backgroundTask(.appRefresh(EpisodeAlerts.refreshTaskID)) {
            await store.refreshUpcoming()
        }
    }

    private func scheduleEpisodeCheck() {
        guard !store.following.isEmpty else { return }
        let request = BGAppRefreshTaskRequest(identifier: EpisodeAlerts.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var started = false
    @State private var tab = AppTab.home
    /// A title opened by tapping the home-screen widget.
    @State private var widgetTitle: Title?

    /// Movies or series on the Top 100 tab. Kept here so the home screen can open either.
    @State private var top100Type = MediaType.movie

    private enum AppTab: Hashable { case home, ask, top100, duet, library }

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
                TabView(selection: $tab) {
                    HomeView(onTop100: { type in
                        top100Type = type
                        tab = .top100
                    })
                        .tabItem { Label("For you", systemImage: "house.fill") }
                        .tag(AppTab.home)
                    AskView()
                        .tabItem { Label("Ask", systemImage: "sparkles") }
                        .tag(AppTab.ask)
                    Top100View(type: $top100Type)
                        .tabItem { Label("Top 100", systemImage: "trophy.fill") }
                        .tag(AppTab.top100)
                    DuetView()
                        // Short label so five tabs fit. The screen itself says "Watch Together".
                        .tabItem { Label("Together", systemImage: "person.2.fill") }
                        .tag(AppTab.duet)
                    LibraryView(onBrowse: { tab = .home })
                        .tabItem { Label("Library", systemImage: "books.vertical") }
                        .tag(AppTab.library)
                }
                .overlay(alignment: .bottom) {
                    ZStack {
                        UndoBar()
                        SeenUndoBar()
                    }
                    .padding(.bottom, 60)
                }
            }
        }
        .tint(Velvet.pink)
        .preferredColorScheme(.dark)
        .sheet(item: $widgetTitle) { title in
            NavigationStack {
                TitleDetailView(title: title)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close") { widgetTitle = nil }
                        }
                    }
            }
            .environment(store)
            .preferredColorScheme(.dark)
            .tint(Velvet.pink)
        }
        .onOpenURL { url in
            // A tap on the home-screen widget: bijou://title?type=tv&id=123
            if WidgetShared.parse(url) != nil {
                guard store.profile.onboarded else { return }
                tab = .home
                Task { widgetTitle = await store.title(forWidgetLink: url) }
                return
            }
            // A Watch Together invite from a QR code or link: bijou://together?d=BIJOU-TOGETHER-...
            guard url.scheme == DuetCodec.scheme, DuetCodec.decode(url.absoluteString) != nil else { return }
            store.pendingDuetInvite = url.absoluteString
            tab = .duet
        }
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
