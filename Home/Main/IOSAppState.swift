#if os(iOS)
import Foundation
import Observation

/// Owned by `HomeApp` so the UI and App Intents share one store.
@Observable
final class IOSAppState {
    let store: SupabaseStore
    let calendarFeed: CalendarFeed
    let notificationPreferences: NotificationPreferences

    init(uiTesting: Bool = UITestSupport.isActive) {
        if uiTesting {
            store = UITestSupport.makeStore()
            calendarFeed = UITestSupport.makeCalendarFeed()
            UITestSupport.resetNotificationPreferences()
            notificationPreferences = NotificationPreferences(center: UITestNotificationCenter())
        } else {
            store = SupabaseStore()
            store.notificationScheduler = NotificationScheduler()
            calendarFeed = CalendarFeed(source: EventKitCalendarSource())
            notificationPreferences = NotificationPreferences()
        }
        store.notificationPreferences = notificationPreferences
        let store = store
        notificationPreferences.onChange = { await store.replanNotifications() }
    }
}
#endif
