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

    func replan(
        tasks: [HouseholdTask],
        appointments: [Appointment],
        stockProducts: [StockProduct],
        pets: [Pet],
        now: Date = .now,
        calendar: Calendar = .current,
        settings: NotificationSettings = NotificationSettings()
    ) async {
        guard !isDisabled else { return }
        let planned = NotificationPlanner.plan(
            tasks: tasks, appointments: appointments, stockProducts: stockProducts,
            petIDs: Set(pets.lazy.filter { $0.deletedAt == nil }.map(\.id)),
            now: now, calendar: calendar, settings: settings)
        // Nothing to schedule must still clear what is pending, and must never prompt.
        if !planned.isEmpty, !(await ensureAuthorization()) { return }
        let pending = await center.pendingNotifications()
        let pendingByID = Dictionary(pending.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let plannedIDs = Set(planned.map(\.id))

        let stale = pending.map(\.id).filter { !plannedIDs.contains($0) }
        if !stale.isEmpty { await center.remove(ids: stale) }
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
