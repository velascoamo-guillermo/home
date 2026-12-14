import AppIntents
import SwiftUI

struct ContentView: View {
    @Environment(SupabaseStore.self) private var store
    @Environment(CalendarFeed.self) private var calendarFeed
    @State private var theme = ThemeStore()
    @State private var selectedTab: AppTab = .home
    @State private var hubPath = NavigationPath()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.isLoading {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.loadError {
                ContentUnavailableView {
                    Label("Connection Error", systemImage: "wifi.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Retry") {
                        Task { await store.loadAll() }
                    }
                }
            } else {
                MainTabView(selectedTab: $selectedTab, hubPath: $hubPath)
            }
        }
        .environment(theme)
        .tint(Palette.accent)
        .preferredColorScheme(theme.colorScheme)
        .task {
            await store.loadAll()
            if UITestSupport.isActive, store.stockProducts.isEmpty {
                await UITestSupport.seed(store)
            }
            if !UITestSupport.isActive { CasitaShortcuts.updateAppShortcutParameters() }
        }
        .task { await calendarFeed.observeChanges() }
        .onOpenURL { url in
            let route = AppRouter.route(host: url.host)
            selectedTab = route.tab
            var path = NavigationPath()
            if let dest = route.hubDestination { path.append(dest) }
            hubPath = path
        }
        .onChange(of: scenePhase) { _, new in
            if new == .active && !UITestSupport.isActive {
                Task { await store.refreshFromLocal() }
            }
            if new == .background && !UITestSupport.isActive && store.loadError == nil && !store.isLoading {
                WidgetSnapshotWriter.write(from: store)
                Task { await store.replanNotifications() }
                CasitaShortcuts.updateAppShortcutParameters()
            }
        }
    }
}

#if DEBUG
#Preview {
    ContentView()
        .environment(SupabaseStore.makeTest())
        .environment(UITestSupport.makeCalendarFeed())
}
#endif
