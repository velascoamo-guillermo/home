#if os(macOS)
import SwiftUI

/// Off by default: macOS already mirrors the iPhone's notifications, so scheduling here too would
/// show each digest twice. The footer says so.
struct MacNotificationsSettingsPane: View {
    @Environment(NotificationPreferences.self) private var prefs
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { prefs.masterEnabled },
                    set: { on in Task { await prefs.setMasterEnabled(on) } }
                )) {
                    Text("Notify on this Mac", tableName: "Notifications")
                }
                .accessibilityIdentifier("macNotificationsToggle")
            } footer: {
                Text("Your iPhone already shows its notifications on this Mac. Turn this on only if you want the Mac to schedule its own, or you will see each summary twice.", tableName: "Notifications")
                    .accessibilityIdentifier("macNotificationsFooter")
            }
            if prefs.masterEnabled {
                if prefs.authorization == .denied {
                    Section { deniedRow }
                }
                Section {
                    Toggle(isOn: Binding(
                        get: { prefs.digestEnabled },
                        set: { on in Task { await prefs.setDigestEnabled(on) } }
                    )) {
                        Text("Daily summary", tableName: "Notifications")
                    }
                    .accessibilityIdentifier("digestToggle")
                    if prefs.digestEnabled {
                        DatePicker(selection: Binding(
                            get: { time },
                            set: { date in
                                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                                Task { await prefs.setDigestTime(hour: parts.hour ?? 8, minute: parts.minute ?? 30) }
                            }),
                            displayedComponents: .hourAndMinute
                        ) {
                            Text("Summary time", tableName: "Notifications")
                        }
                        .accessibilityIdentifier("digestTime")
                    }
                    Toggle(isOn: Binding(
                        get: { prefs.remindersEnabled },
                        set: { on in Task { await prefs.setRemindersEnabled(on) } }
                    )) {
                        Text("Remind me of appointments", tableName: "Notifications")
                    }
                    .accessibilityIdentifier("remindersToggle")
                }
            }
        }
        .formStyle(.grouped)
        .task { await prefs.refreshAuthorization() }
    }

    private var time: Date {
        Calendar.current.date(bySettingHour: prefs.digestHour, minute: prefs.digestMinute, second: 0, of: .now) ?? .now
    }

    private var deniedRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notifications are off", tableName: "Notifications")
                .font(.headline)
            Text("Turn them on in System Settings to get the daily summary and appointment reminders.", tableName: "Notifications")
                .foregroundStyle(Palette.inkSecondary)
            Button(SystemSettingsURL.openButtonTitle) {
                if let url = SystemSettingsURL.notificationSettings { openURL(url) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notificationsDeniedRow")
    }
}
#endif
