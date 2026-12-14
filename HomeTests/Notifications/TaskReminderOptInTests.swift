import Testing
import Foundation
import Supabase
@testable import Casita

@Suite("Task reminder opt-in") @MainActor struct TaskReminderOptInTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "optin-\(UUID().uuidString)")! }

    @Test func optInPersistsAcrossInstancesAndNotifies() async {
        let d = defaults()
        let prefs = NotificationPreferences(defaults: d, center: FakeCenter())
        var changes = 0
        prefs.onChange = { changes += 1 }
        let id = UUID()
        await prefs.setTaskReminder(id, on: true)
        #expect(changes == 1)
        #expect(NotificationPreferences(defaults: d, center: FakeCenter()).isTaskReminderOn(id))
        await prefs.setTaskReminder(id, on: false)
        #expect(!NotificationPreferences(defaults: d, center: FakeCenter()).isTaskReminderOn(id))
    }

    @Test func pruneDropsIdsOfMissingTasks() async {
        let d = defaults()
        let prefs = NotificationPreferences(defaults: d, center: FakeCenter())
        let keep = UUID(), gone = UUID()
        await prefs.setTaskReminder(keep, on: true)
        await prefs.setTaskReminder(gone, on: true)
        prefs.pruneTaskReminders(keeping: [keep])
        #expect(prefs.taskReminderIDs == [keep])
        #expect(NotificationPreferences(defaults: d, center: FakeCenter()).taskReminderIDs == [keep])
    }

    @Test func hydratePrunesOptInsForDeletedTasks() async throws {
        let store = await BudgetFixtures.makeStore()
        let d = defaults()
        let prefs = NotificationPreferences(defaults: d, center: FakeCenter())
        store.notificationPreferences = prefs
        let live = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: .now)
        let ghost = UUID()
        try await store.addTask(live)
        await prefs.setTaskReminder(live.id, on: true)
        await prefs.setTaskReminder(ghost, on: true)
        try await store.hydrate()
        #expect(prefs.taskReminderIDs == [live.id])
        #expect(NotificationPreferences(defaults: d, center: FakeCenter()).taskReminderIDs == [live.id])
    }

    @Test func deletingATaskRemovesItsOptInAndPendingRequest() async throws {
        let store = await BudgetFixtures.makeStore()
        let center = FakeCenter()
        let prefs = NotificationPreferences(defaults: defaults(), center: center)
        store.notificationPreferences = prefs
        store.notificationScheduler = NotificationScheduler(center: center, isDisabled: false)
        prefs.onChange = { await store.replanNotifications() }
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: Date.now.addingTimeInterval(3 * 86_400))
        try await store.addTask(t)
        await prefs.setTaskReminder(t.id, on: true)
        #expect(center.added.contains { $0.id == "task.\(t.id.uuidString)" })
        try await store.deleteTask(t)
        #expect(center.removedIDs.contains("task.\(t.id.uuidString)"))
        #expect(!prefs.isTaskReminderOn(t.id))
    }

    @Test func turningOffOptInRemovesThePendingRequest() async throws {
        let store = await BudgetFixtures.makeStore()
        let center = FakeCenter()
        let prefs = NotificationPreferences(defaults: defaults(), center: center)
        store.notificationPreferences = prefs
        store.notificationScheduler = NotificationScheduler(center: center, isDisabled: false)
        prefs.onChange = { await store.replanNotifications() }
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: Date.now.addingTimeInterval(3 * 86_400))
        try await store.addTask(t)
        await prefs.setTaskReminder(t.id, on: true)
        await prefs.setTaskReminder(t.id, on: false)
        #expect(center.removedIDs.contains("task.\(t.id.uuidString)"))
    }
}
