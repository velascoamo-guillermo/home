import Foundation
import Observation

/// Per-device notification choices (UserDefaults) plus the authorization state the
/// Settings section and the Agenda card react to.
@MainActor
@Observable
final class NotificationPreferences {
    private enum Key {
        static let digestEnabled = "notifications.digest.enabled"
        static let remindersEnabled = "notifications.reminders.enabled"
        static let digestHour = "notifications.digest.hour"
        static let digestMinute = "notifications.digest.minute"
        static let cardResolved = "notifications.digestCard.resolved"
    }

    static let storedKeys = [Key.digestEnabled, Key.remindersEnabled, Key.digestHour, Key.digestMinute, Key.cardResolved]

    private let defaults: UserDefaults
    private let center: any NotificationCenterProviding

    private(set) var digestEnabled: Bool
    private(set) var remindersEnabled: Bool
    private(set) var digestHour: Int
    private(set) var digestMinute: Int
    private(set) var authorization: NotificationAuthorization = .authorized
    private var isCardResolved: Bool
    private var hasLoadedAuthorization = false

    /// Called after every change so the owner can replan.
    @ObservationIgnored var onChange: @MainActor () async -> Void = {}

    init(defaults: UserDefaults = .standard, center: any NotificationCenterProviding = SystemNotificationCenter()) {
        let fallback = NotificationSettings()
        self.defaults = defaults
        self.center = center
        digestEnabled = defaults.object(forKey: Key.digestEnabled) as? Bool ?? fallback.isEnabled
        remindersEnabled = defaults.object(forKey: Key.remindersEnabled) as? Bool ?? fallback.remindersEnabled
        digestHour = defaults.object(forKey: Key.digestHour) as? Int ?? fallback.digestHour
        digestMinute = defaults.object(forKey: Key.digestMinute) as? Int ?? fallback.digestMinute
        isCardResolved = defaults.bool(forKey: Key.cardResolved)
    }

    var settings: NotificationSettings {
        NotificationSettings(isEnabled: digestEnabled, remindersEnabled: remindersEnabled,
                             digestHour: digestHour, digestMinute: digestMinute)
    }

    var showsDigestCard: Bool {
        hasLoadedAuthorization && !isCardResolved && (authorization == .notDetermined || authorization == .provisional)
    }

    func refreshAuthorization() async {
        authorization = await center.authorizationStatus()
        hasLoadedAuthorization = true
    }

    func setDigestEnabled(_ on: Bool) async {
        digestEnabled = on
        defaults.set(on, forKey: Key.digestEnabled)
        await applyChange(upgrading: on)
    }

    func setRemindersEnabled(_ on: Bool) async {
        remindersEnabled = on
        defaults.set(on, forKey: Key.remindersEnabled)
        await applyChange(upgrading: on)
    }

    func setDigestTime(hour: Int, minute: Int) async {
        digestHour = hour
        digestMinute = minute
        defaults.set(hour, forKey: Key.digestHour)
        defaults.set(minute, forKey: Key.digestMinute)
        await onChange()
    }

    func dismissDigestCard() {
        isCardResolved = true
        defaults.set(true, forKey: Key.cardResolved)
    }

    func acceptDigestCard() async {
        dismissDigestCard()
        await setDigestEnabled(true)
    }

    /// Turning a setting on while authorization is provisional or undecided asks for the
    /// full alert grant; denied stays denied and the Settings row points at system Settings.
    private func applyChange(upgrading: Bool) async {
        await refreshAuthorization()
        if upgrading, authorization == .provisional || authorization == .notDetermined {
            _ = await center.requestAuthorization()
            await refreshAuthorization()
        }
        await onChange()
    }
}
