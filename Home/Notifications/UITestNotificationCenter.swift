import Foundation

/// UI-test stand-in: the authorization status comes from `-uitest.notificationAuth`, nothing
/// reaches the system and no permission prompt can appear.
@MainActor
final class UITestNotificationCenter: NotificationCenterProviding {
    static let argumentKey = "uitest.notificationAuth"

    private var status: NotificationAuthorization

    init(defaults: UserDefaults = .standard) {
        switch defaults.string(forKey: Self.argumentKey)?.lowercased() {
        case "denied": status = .denied
        case "notdetermined": status = .notDetermined
        case "authorized": status = .authorized
        default: status = .provisional
        }
    }

    func authorizationStatus() async -> NotificationAuthorization { status }

    func requestProvisionalAuthorization() async -> Bool {
        if status == .notDetermined { status = .provisional }
        return status != .denied
    }

    func requestAuthorization() async -> Bool {
        if status != .denied { status = .authorized }
        return status != .denied
    }

    func pendingNotifications() async -> [PlannedNotification] { [] }
    func add(_ notification: PlannedNotification) async {}
    func remove(ids: [String]) async {}
}
