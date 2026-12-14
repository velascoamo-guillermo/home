import Testing
import Foundation
@testable import Casita

@Suite("Notifications master switch") @MainActor struct MacNotificationsMasterTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "master-\(UUID().uuidString)")! }

    private func rig(masterDefault: Bool, center: FakeCenter, defaults: UserDefaults? = nil)
        async -> (SupabaseStore, NotificationPreferences) {
        let store = await BudgetFixtures.makeStore()
        let prefs = NotificationPreferences(defaults: defaults ?? self.defaults(), center: center, masterDefault: masterDefault)
        store.notificationPreferences = prefs
        store.notificationScheduler = NotificationScheduler(center: center, isDisabled: false)
        prefs.onChange = { await store.replanNotifications() }
        return (store, prefs)
    }

    private func dueSoon() -> HouseholdTask {
        HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: Date.now.addingTimeInterval(3 * 86_400))
    }

    @Test func masterDefaultDecidesTheFirstValue() {
        #expect(NotificationPreferences(defaults: defaults(), center: FakeCenter()).masterEnabled)
        #expect(!NotificationPreferences(defaults: defaults(), center: FakeCenter(), masterDefault: false).masterEnabled)
    }

    @Test func masterOffLeavesNothingPendingEvenWithOptInsAndStaleRequests() async throws {
        let center = FakeCenter()
        center.pending = [PlannedNotification(id: "digest.stale", title: "x", body: "y",
                                              trigger: DateComponents(hour: 8), category: nil, userInfo: [:])]
        let (store, prefs) = await rig(masterDefault: false, center: center)
        let t = dueSoon()
        try await store.addTask(t)
        await prefs.setTaskReminder(t.id, on: true)
        await store.replanNotifications()
        #expect(center.pending.isEmpty)
        #expect(center.added.isEmpty)
    }

    @Test func masterOffNeverPromptsForPermission() async throws {
        let center = FakeCenter()
        center.status = .notDetermined
        let (store, _) = await rig(masterDefault: false, center: center)
        try await store.addTask(dueSoon())
        await store.replanNotifications()
        #expect(center.provisionalRequests == 0)
        #expect(center.fullRequests == 0)
    }

    @Test func turningMasterOnSchedulesAndOffClears() async throws {
        let center = FakeCenter()
        let (store, prefs) = await rig(masterDefault: false, center: center)
        let t = dueSoon()
        try await store.addTask(t)
        await prefs.setTaskReminder(t.id, on: true)
        #expect(center.pending.isEmpty)
        await prefs.setMasterEnabled(true)
        #expect(center.pending.contains { $0.id == "task.\(t.id.uuidString)" })
        await prefs.setMasterEnabled(false)
        #expect(center.pending.isEmpty)
    }

    @Test func masterPersistsAcrossInstances() async {
        let d = defaults()
        let prefs = NotificationPreferences(defaults: d, center: FakeCenter(), masterDefault: false)
        await prefs.setMasterEnabled(true)
        #expect(NotificationPreferences(defaults: d, center: FakeCenter(), masterDefault: false).masterEnabled)
    }

    @Test(arguments: [NotificationAuthorization.notDetermined, .provisional])
    func masterOffNeverRequestsAuthorizationFromAnyEntryPoint(status: NotificationAuthorization) async throws {
        let center = FakeCenter()
        center.status = status
        let (store, prefs) = await rig(masterDefault: false, center: center)
        let t = dueSoon()
        try await store.addTask(t)
        await prefs.setTaskReminder(t.id, on: true)
        await prefs.setDigestEnabled(true)
        await prefs.setRemindersEnabled(true)
        #expect(center.fullRequests == 0)
        #expect(center.pending.isEmpty)
    }

    @Test func taskOptInIsOfferedOnlyWhenMasterAndRemindersAreOn() async {
        let prefs = NotificationPreferences(defaults: defaults(), center: FakeCenter(), masterDefault: false)
        #expect(!prefs.canOptInTasks)
        await prefs.setMasterEnabled(true)
        #expect(prefs.canOptInTasks)
        await prefs.setRemindersEnabled(false)
        #expect(!prefs.canOptInTasks)
    }
}
