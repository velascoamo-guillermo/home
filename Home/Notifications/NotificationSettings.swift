import Foundation

nonisolated struct NotificationSettings: Hashable, Sendable {
    /// The daily digest.
    var isEnabled: Bool = true
    var remindersEnabled: Bool = true
    var digestHour: Int = 8
    var digestMinute: Int = 30
}
