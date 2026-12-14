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
        static let taskReminders = "notifications.taskReminders.ids"
        static let master = "notifications.master.enabled"
    }

    static let storedKeys = [Key.digestEnabled, Key.remindersEnabled, Key.digestHour, Key.digestMinute, Key.cardResolved, Key.taskReminders, Key.master]

    private let defaults: UserDefaults
    private let center: any NotificationCenterProviding

    /// Device-wide switch above the digest and reminder choices. Off on the Mac by default: macOS already
    /// mirrors the iPhone's notifications, so scheduling here too would show each one twice.
    private(set) var masterEnabled: Bool
    private(set) var digestEnabled: Bool
    private(set) var remindersEnabled: Bool
    private(set) var digestHour: Int
    private(set) var digestMinute: Int
    private(set) var authorization: NotificationAuthorization = .authorized
    /// Tasks this device reminds about. Per device on purpose: no schema change, and each person opts in on their own phone.
    private(set) var taskReminderIDs: Set<UUID>
    private var isCardResolved: Bool
    private var hasLoadedAuthorization = false

    /// Called after every change so the owner can replan.
    @ObservationIgnored var onChange: @MainActor () async -> Void = {}

    init(defaults: UserDefaults = .standard, center: any NotificationCenterProviding = SystemNotificationCenter(),
         masterDefault: Bool = true) {
        let fallback = NotificationSettings()
        self.defaults = defaults
        self.center = center
        masterEnabled = defaults.object(forKey: Key.master) as? Bool ?? masterDefault
        digestEnabled = defaults.object(forKey: Key.digestEnabled) as? Bool ?? fallback.isEnabled
        remindersEnabled = defaults.object(forKey: Key.remindersEnabled) as? Bool ?? fallback.remindersEnabled
        digestHour = defaults.object(forKey: Key.digestHour) as? Int ?? fallback.digestHour
        digestMinute = defaults.object(forKey: Key.digestMinute) as? Int ?? fallback.digestMinute
        isCardResolved = defaults.bool(forKey: Key.cardResolved)
        taskReminderIDs = Set((defaults.stringArray(forKey: Key.taskReminders) ?? []).compactMap(UUID.init(uuidString:)))
    }

    var settings: NotificationSettings {
        NotificationSettings(isEnabled: digestEnabled, remindersEnabled: remindersEnabled,
                             digestHour: digestHour, digestMinute: digestMinute)
    }

    /// What the scheduler plans from: everything off while the master switch is off, so pending requests are cleared.
    var activeSettings: NotificationSettings {
        masterEnabled ? settings : NotificationSettings(isEnabled: false, remindersEnabled: false,
                                                        digestHour: digestHour, digestMinute: digestMinute)
    }

    /// Whether per-task reminder entry points should show: the master switch is off on the Mac by default, and a
    /// toggle there would otherwise ask for permission and then schedule nothing.
    var canOptInTasks: Bool { masterEnabled && remindersEnabled }

    var activeTaskReminderIDs: Set<UUID> { masterEnabled ? taskReminderIDs : [] }

    var showsDigestCard: Bool {
        hasLoadedAuthorization && !isCardResolved && (authorization == .notDetermined || authorization == .provisional)
    }

    func refreshAuthorization() async {
        authorization = await center.authorizationStatus()
        hasLoadedAuthorization = true
    }

    func setMasterEnabled(_ on: Bool) async {
        masterEnabled = on
        defaults.set(on, forKey: Key.master)
        await applyChange(upgrading: on)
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

    func isTaskReminderOn(_ id: UUID) -> Bool { taskReminderIDs.contains(id) }

    func setTaskReminder(_ id: UUID, on: Bool) async {
        guard taskReminderIDs.contains(id) != on else { return }
        if on { taskReminderIDs.insert(id) } else { taskReminderIDs.remove(id) }
        persistTaskReminders()
        await applyChange(upgrading: on)
    }

    /// Drops opt-ins for tasks that no longer exist. Does not replan: callers hydrate right before a replan.
    func pruneTaskReminders(keeping live: Set<UUID>) {
        let kept = taskReminderIDs.intersection(live)
        guard kept != taskReminderIDs else { return }
        taskReminderIDs = kept
        persistTaskReminders()
    }

    private func persistTaskReminders() {
        defaults.set(taskReminderIDs.map(\.uuidString).sorted(), forKey: Key.taskReminders)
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
        if upgrading, masterEnabled, authorization == .provisional || authorization == .notDetermined {
            _ = await center.requestAuthorization()
            await refreshAuthorization()
        }
        await onChange()
    }
}
