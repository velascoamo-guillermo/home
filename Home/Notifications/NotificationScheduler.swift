import Foundation

/// Diffs the planner output against what the system already has pending, so an
/// unchanged plan costs zero add/remove calls.
@MainActor
final class NotificationScheduler {
    private let center: any NotificationCenterProviding
    private let isDisabled: Bool

    init(center: any NotificationCenterProviding = SystemNotificationCenter(),
         isDisabled: Bool = UITestSupport.isActive) {
        self.center = center
        self.isDisabled = isDisabled
    }

    private var generation = 0
    private var tail: Task<Void, Never>?

    /// Replans run one at a time. A replan queued behind a running one is dropped if a
    /// newer one arrives before it starts, so the system always ends at the latest plan.
    func replan(
        tasks: [HouseholdTask],
        appointments: [Appointment],
        stockProducts: [StockProduct],
        pets: [Pet],
        now: Date = .now,
        calendar: Calendar = .current,
        settings: NotificationSettings = NotificationSettings(),
        taskReminderIDs: Set<UUID> = []
    ) async {
        guard !isDisabled else { return }
        generation += 1
        let mine = generation
        let previous = tail
        let task = Task {
            await previous?.value
            guard mine == generation else { return }
            await apply(tasks: tasks, appointments: appointments, stockProducts: stockProducts,
                        pets: pets, now: now, calendar: calendar, settings: settings,
                        taskReminderIDs: taskReminderIDs)
        }
        tail = task
        await task.value
    }

    private func apply(
        tasks: [HouseholdTask], appointments: [Appointment], stockProducts: [StockProduct],
        pets: [Pet], now: Date, calendar: Calendar, settings: NotificationSettings,
        taskReminderIDs: Set<UUID>
    ) async {
        let planned = NotificationPlanner.plan(
            tasks: tasks, appointments: appointments, stockProducts: stockProducts,
            petIDs: Set(pets.lazy.filter { $0.deletedAt == nil }.map(\.id)),
            now: now, calendar: calendar, settings: settings, taskReminderIDs: taskReminderIDs)
        // Nothing to schedule must never prompt. Removal needs no permission, so stale
        // requests are cleared even when adding is not allowed.
        let canAdd = planned.isEmpty ? true : await ensureAuthorization()
        let pending = await center.pendingNotifications()
        let pendingByID = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let plannedIDs = Set(planned.map(\.id))

        let stale = pending.map(\.id).filter { !plannedIDs.contains($0) }
        if !stale.isEmpty { await center.remove(ids: stale) }
        guard canAdd else { return }
        for notification in planned where pendingByID[notification.id] != notification {
            await center.add(notification)
        }
    }

    /// `.provisional` delivers quietly to Notification Center without showing a prompt.
    private func ensureAuthorization() async -> Bool {
        switch await center.authorizationStatus() {
        case .authorized, .provisional: return true
        case .denied: return false
        case .notDetermined: return await center.requestProvisionalAuthorization()
        }
    }
}
