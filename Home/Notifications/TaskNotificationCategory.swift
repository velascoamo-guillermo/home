import Foundation
import UserNotifications

/// Lock Screen actions for a task reminder. Both run in the background and need no unlock:
/// completing or snoozing a chore is low-risk, and the stale-occurrence guard protects the rest.
nonisolated enum TaskNotificationCategory {
    static let identifier = "task.due"
    static let doneAction = "task.done"
    static let snoozeAction = "task.snooze"

    static func make() -> UNNotificationCategory {
        let done = UNNotificationAction(
            identifier: doneAction,
            title: String(localized: "Done", table: "Notifications"),
            options: [])
        let snooze = UNNotificationAction(
            identifier: snoozeAction,
            title: String(localized: "Tomorrow", table: "Notifications"),
            options: [])
        return UNNotificationCategory(identifier: identifier, actions: [done, snooze],
                                      intentIdentifiers: [], options: [])
    }
}
