import Foundation

nonisolated struct PlannedNotification: Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var body: String
    var trigger: DateComponents
    var category: String?
    var userInfo: [String: String] = [:]
}
