#if os(iOS)
import Foundation
import Observation

/// Owned by `HomeApp` so the UI and App Intents share one store.
@Observable
final class IOSAppState {
    let store: SupabaseStore
    let calendarFeed: CalendarFeed

    init(uiTesting: Bool = UITestSupport.isActive) {
        if uiTesting {
            store = UITestSupport.makeStore()
            calendarFeed = UITestSupport.makeCalendarFeed()
        } else {
            store = SupabaseStore()
            store.notificationScheduler = NotificationScheduler()
            calendarFeed = CalendarFeed(source: EventKitCalendarSource())
        }
    }
}
#endif
