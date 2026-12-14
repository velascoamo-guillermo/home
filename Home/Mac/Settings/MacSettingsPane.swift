#if os(macOS)
import SwiftUI

enum MacSettingsPane: String, CaseIterable {
    case calendars, sync, notifications

    var title: String {
        switch self {
        case .calendars: "Calendars"
        case .sync:      "Sync"
        case .notifications: "Notifications"
        }
    }

    var label: Text {
        switch self {
        case .calendars: Text("Calendars")
        case .sync:      Text("Sync")
        case .notifications: Text("Notifications pane title", tableName: "Notifications")
        }
    }

    var systemImage: String {
        switch self {
        case .calendars: "calendar"
        case .sync:      "arrow.triangle.2.circlepath"
        case .notifications: "bell"
        }
    }
}
#endif
