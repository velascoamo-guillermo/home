import Foundation

nonisolated enum NotificationAuthorization: Sendable {
    case notDetermined, denied, provisional, authorized
}

/// Seam over `UNUserNotificationCenter` so the scheduler is unit-testable with a fake.
@MainActor
protocol NotificationCenterProviding: AnyObject {
    func authorizationStatus() async -> NotificationAuthorization
    func requestProvisionalAuthorization() async -> Bool
    /// Prompts for the full `.alert/.sound/.badge` grant; upgrades a provisional one.
    func requestAuthorization() async -> Bool
    func pendingNotifications() async -> [PlannedNotification]
    func add(_ notification: PlannedNotification) async
    func remove(ids: [String]) async
}
