#if os(iOS)
import Foundation
import UserNotifications

/// Set as the `UNUserNotificationCenter` delegate in `HomeApp.init`, before launch finishes, so an
/// action tapped while the app is killed is delivered to a freshly launched process.
final class TaskNotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    private let store: SupabaseStore

    @MainActor init(store: SupabaseStore) {
        self.store = store
    }

    @MainActor func install(center: UNUserNotificationCenter = .current()) {
        center.setNotificationCategories([TaskNotificationCategory.make()])
        center.delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        var info: [String: String] = [:]
        for (key, value) in response.notification.request.content.userInfo {
            if let key = key as? String, let value = value as? String { info[key] = value }
        }
        _ = await handle(action: action, info: info)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    @MainActor private func handle(action: String, info: [String: String]) async -> Bool {
        await TaskNotificationHandler.handle(actionIdentifier: action, userInfo: info, store: store)
    }
}
#endif
