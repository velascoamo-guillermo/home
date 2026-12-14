import Foundation
#if os(iOS)
import UIKit
#endif

enum SystemSettingsURL {
    /// Where people re-enable calendar access: the app's page in Settings on iOS,
    /// System Settings ▸ Privacy & Security ▸ Calendars on macOS.
    static var calendarPrivacy: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }

    /// Where people re-enable notifications: the app's notification page on iOS,
    /// System Settings ▸ Notifications on macOS.
    static var notificationSettings: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        #else
        URL(string: UIApplication.openNotificationSettingsURLString)
        #endif
    }

    static var openButtonTitle: LocalizedStringResource {
        #if os(macOS)
        LocalizedStringResource("Open System Settings", table: "Notifications")
        #else
        LocalizedStringResource("Open Settings", table: "Notifications")
        #endif
    }
}
