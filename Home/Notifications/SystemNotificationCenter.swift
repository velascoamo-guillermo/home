import Foundation
import UserNotifications

@MainActor
final class SystemNotificationCenter: NotificationCenterProviding {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorizationStatus() async -> NotificationAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .provisional: .provisional
        default: .authorized
        }
    }

    func requestProvisionalAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge, .provisional])) ?? false
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func pendingNotifications() async -> [PlannedNotification] {
        await center.pendingNotificationRequests().compactMap { request in
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger else { return nil }
            var info: [String: String] = [:]
            for (key, value) in request.content.userInfo {
                if let key = key as? String, let value = value as? String { info[key] = value }
            }
            return PlannedNotification(
                id: request.identifier,
                title: request.content.title,
                body: request.content.body,
                trigger: trigger.dateComponents,
                category: request.content.categoryIdentifier.isEmpty ? nil : request.content.categoryIdentifier,
                userInfo: info)
        }
    }

    func add(_ notification: PlannedNotification) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.userInfo = notification.userInfo
        if let category = notification.category { content.categoryIdentifier = category }
        let trigger = UNCalendarNotificationTrigger(dateMatching: notification.trigger, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: trigger))
    }

    func remove(ids: [String]) async {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}
