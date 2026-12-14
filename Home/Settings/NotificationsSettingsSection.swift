#if os(iOS)
import SwiftUI

struct NotificationsSettingsSection: View {
    @Environment(NotificationPreferences.self) private var prefs
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Section {
            if prefs.authorization == .denied {
                deniedRow
            }
            Toggle(isOn: Binding(
                get: { prefs.digestEnabled },
                set: { on in Task { await prefs.setDigestEnabled(on) } }
            )) {
                Label { Text("Daily summary", tableName: "Notifications") } icon: { Image(systemName: "sun.max") }
            }
            .accessibilityIdentifier("digestToggle")
            if prefs.digestEnabled {
                DatePicker(
                    selection: Binding(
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
                Label { Text("Remind me of appointments", tableName: "Notifications") } icon: { Image(systemName: "stethoscope") }
            }
            .accessibilityIdentifier("remindersToggle")
        } header: {
            Text("Notices", tableName: "Notifications")
        }
        .task { await prefs.refreshAuthorization() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await prefs.refreshAuthorization() } }
        }
    }

    private var time: Date {
        Calendar.current.date(bySettingHour: prefs.digestHour, minute: prefs.digestMinute, second: 0, of: .now) ?? .now
    }

    private var deniedRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notifications are off", tableName: "Notifications")
                .font(.subheadline.weight(.semibold))
            Text("Turn them on in Settings to get the daily summary and appointment reminders.", tableName: "Notifications")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
            Button(SystemSettingsURL.openButtonTitle) {
                if let url = SystemSettingsURL.notificationSettings { openURL(url) }
            }
            .buttonStyle(.borderless)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notificationsDeniedRow")
    }
}
#endif
