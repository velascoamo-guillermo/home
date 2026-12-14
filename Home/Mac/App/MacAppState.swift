#if os(macOS)
import Foundation
import AppIntents
import Observation

/// Owned by `HomeApp` so every window and the Settings scene share one store and one sync engine.
@Observable
final class MacAppState {
    let store: SupabaseStore
    let calendarFeed: CalendarFeed
    let bootstrap: MacBootstrap
    let notificationPreferences: NotificationPreferences
    /// `UNUserNotificationCenter.delegate` is weak, so this keeps the responder alive. Nil in UI tests.
    let notificationResponder: TaskNotificationResponder?

    init() {
        UITestSupport.resetMacSettingsPane()
        let store = UITestSupport.isActive ? UITestSupport.makeStore() : SupabaseStore()
        let feed = UITestSupport.isActive
            ? UITestSupport.makeCalendarFeed()
            : CalendarFeed(source: EventKitCalendarSource())
        self.store = store
        self.calendarFeed = feed
        let prefs: NotificationPreferences
        if UITestSupport.isActive {
            UITestSupport.resetNotificationPreferences()
            prefs = NotificationPreferences(center: UITestNotificationCenter(), masterDefault: false)
            notificationResponder = nil
        } else {
            store.notificationScheduler = NotificationScheduler()
            prefs = NotificationPreferences(masterDefault: false)
            notificationResponder = TaskNotificationResponder(store: store)
        }
        notificationPreferences = prefs
        store.notificationPreferences = prefs
        let responder = notificationResponder
        prefs.onChange = { [weak prefs] in
            if prefs?.masterEnabled == true { responder?.install() }
            await store.replanNotifications()
        }
        self.bootstrap = MacBootstrap(
            load: {
                await store.loadAll()
                if UITestSupport.isActive, store.stockProducts.isEmpty {
                    await UITestSupport.seed(store)
                }
                if !UITestSupport.isActive { CasitaShortcuts.updateAppShortcutParameters() }
            },
            observe: { await feed.observeChanges() },
            refresh: {
                guard !UITestSupport.isActive else { return }
                await store.refreshFromLocal()
                await feed.reload()
            },
            resign: {
                guard !UITestSupport.isActive, store.loadError == nil, !store.isLoading else { return }
                WidgetSnapshotWriter.write(from: store)
                CasitaShortcuts.updateAppShortcutParameters()
            })
    }

    /// Called from `HomeApp.init`, before launch finishes, so a notification action on a killed app reaches the
    /// delegate. Stays unregistered while the Mac master switch is off.
    func installNotificationHandling() {
        if notificationPreferences.masterEnabled { notificationResponder?.install() }
    }
}
#endif
