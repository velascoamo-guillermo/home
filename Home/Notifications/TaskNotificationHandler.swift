import Foundation
import UserNotifications

/// Runs a task-reminder action through `TaskIntentActions`, the single completion path, so the
/// stale-occurrence guard (another phone already completed or moved the task) applies here too.
@MainActor enum TaskNotificationHandler {
    /// Returns whether an action was recognised and attempted. A stale occurrence is attempted
    /// and silently dropped: no error, no stock change.
    static func handle(actionIdentifier: String, userInfo: [String: String], store: SupabaseStore) async -> Bool {
        guard actionIdentifier == TaskNotificationCategory.doneAction
                || actionIdentifier == TaskNotificationCategory.snoozeAction,
              let rawID = userInfo["taskId"], let taskID = UUID(uuidString: rawID),
              let rawOccurrence = userInfo["occurrence"], let seconds = TimeInterval(rawOccurrence)
        else { return false }
        let occurrence = Date(timeIntervalSince1970: seconds)
        do {
            if actionIdentifier == TaskNotificationCategory.doneAction {
                _ = try await TaskIntentActions.complete(taskID: taskID, expectedDueDate: occurrence, store: store)
            } else {
                _ = try await TaskIntentActions.snooze(taskID: taskID, expectedDueDate: occurrence, store: store)
            }
        } catch {
            // Nothing to show from a background action; the next foreground sync reconciles.
        }
        // No scene is connected for a Lock Screen action, so nothing else replans before the process suspends.
        await store.replanNotifications()
        await TaskIntentActions.finish(store: store)
        return true
    }
}
