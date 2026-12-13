import Foundation

nonisolated struct NotificationSettings: Hashable, Sendable {
    var isEnabled: Bool = true
    var digestHour: Int = 8
    var digestMinute: Int = 30
}
