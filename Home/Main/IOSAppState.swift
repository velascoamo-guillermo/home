#if os(iOS)
import Foundation
import Observation

/// Owned by `HomeApp` so the UI and App Intents share one store.
@Observable
final class IOSAppState {
    let store: SupabaseStore
    let calendarFeed: CalendarFeed
    let notificationPreferences: NotificationPreferences
    /// `UNUserNotificationCenter.delegate` is weak, so this keeps the responder alive. Nil in UI tests.
    private let notificationResponder: TaskNotificationResponder?

    init(uiTesting: Bool = UITestSupport.isActive) {
        if uiTesting {
            store = UITestSupport.makeStore()
            calendarFeed = UITestSupport.makeCalendarFeed()
            UITestSupport.resetNotificationPreferences()
            notificationPreferences = NotificationPreferences(center: UITestNotificationCenter())
            notificationResponder = nil
        } else {
            store = SupabaseStore()
            store.notificationScheduler = NotificationScheduler()
            calendarFeed = CalendarFeed(source: EventKitCalendarSource())
            notificationPreferences = NotificationPreferences()
            notificationResponder = TaskNotificationResponder(store: store)
        }
        store.notificationPreferences = notificationPreferences
        let store = store
        notificationPreferences.onChange = { await store.replanNotifications() }
    }

    /// Called from `HomeApp.init`, before launch finishes, so a Lock Screen action on a killed app reaches the delegate.
    func installNotificationHandling() {
        notificationResponder?.install()
    }
}
#endif
