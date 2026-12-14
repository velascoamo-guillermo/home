import Testing
import Foundation
import UserNotifications
@testable import Casita

@Suite("TaskNotificationHandler") @MainActor struct TaskNotificationHandlerTests {
    private let due = BudgetFixtures.date(2026, 12, 10)

    private func seeded(due taskDue: Date) async throws -> (SupabaseStore, HouseholdTask, StockProduct) {
        let store = await BudgetFixtures.makeStore()
        let product = StockProduct(name: "Detergente", level: .full)
        let task = HouseholdTask(title: "Lavar", intervalDays: 7, nextDueDate: taskDue, productId: product.id)
        let local = try #require(store._local)
        try await local.upsert([task], enqueue: false)
        try await local.upsert([product], enqueue: false)
        store.householdTasks = [task]
        store.stockProducts = [product]
        return (store, task, product)
    }

    private func info(_ task: HouseholdTask, occurrence: Date) -> [String: String] {
        ["taskId": task.id.uuidString, "occurrence": String(Int(occurrence.timeIntervalSince1970))]
    }

    @Test func categoryHasBackgroundActionsWithoutAuthentication() {
        let category = TaskNotificationCategory.make()
        #expect(category.identifier == "task.due")
        #expect(category.actions.map(\.identifier) == ["task.done", "task.snooze"])
        #expect(category.actions.allSatisfy { $0.options.isDisjoint(with: [.authenticationRequired, .foreground]) })
    }

    @Test func hechoCompletesTheTask() async throws {
        let (store, task, product) = try await seeded(due: due)
        let handled = await TaskNotificationHandler.handle(
            actionIdentifier: "task.done", userInfo: info(task, occurrence: due), store: store)
        #expect(handled)
        #expect((store.householdTasks.first { $0.id == task.id }?.nextDueDate ?? .distantPast) > due)
        #expect(store.stockProducts.first { $0.id == product.id }?.level == product.level.steppedDown())
    }

    @Test func staleHechoDoesNotDecrementStockOrThrow() async throws {
        // Another phone already moved the task on; the notification still carries the old occurrence.
        let advanced = Calendar.current.date(byAdding: .day, value: 7, to: due)!
        let (store, task, product) = try await seeded(due: advanced)
        let handled = await TaskNotificationHandler.handle(
            actionIdentifier: "task.done", userInfo: info(task, occurrence: due), store: store)
        #expect(handled)
        #expect(store.stockProducts.first { $0.id == product.id }?.level == .full)
        #expect(store.householdTasks.first { $0.id == task.id }?.nextDueDate == advanced)
    }

    @Test func mananaSnoozesOneDay() async throws {
        let (store, task, _) = try await seeded(due: due)
        _ = await TaskNotificationHandler.handle(
            actionIdentifier: "task.snooze", userInfo: info(task, occurrence: due), store: store)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: due)!
        #expect(store.householdTasks.first { $0.id == task.id }?.nextDueDate == tomorrow)
    }

    @Test func plainTapAndUnknownPayloadAreIgnored() async throws {
        let (store, task, _) = try await seeded(due: due)
        let tap = await TaskNotificationHandler.handle(
            actionIdentifier: UNNotificationDefaultActionIdentifier, userInfo: info(task, occurrence: due), store: store)
        let bad = await TaskNotificationHandler.handle(actionIdentifier: "task.done", userInfo: [:], store: store)
        #expect(!tap && !bad)
        #expect(store.householdTasks.first { $0.id == task.id }?.nextDueDate == due)
    }

    private func wired(interval: Int) async throws -> (SupabaseStore, FakeCenter, HouseholdTask) {
        let store = await BudgetFixtures.makeStore()
        let center = FakeCenter()
        let prefs = NotificationPreferences(
            defaults: UserDefaults(suiteName: "handler-\(UUID().uuidString)")!, center: center)
        store.notificationPreferences = prefs
        store.notificationScheduler = NotificationScheduler(center: center, isDisabled: false)
        let task = HouseholdTask(
            title: "Regar", intervalDays: interval, nextDueDate: Date.now.addingTimeInterval(3 * 86_400))
        try await store.addTask(task)
        await prefs.setTaskReminder(task.id, on: true)
        return (store, center, task)
    }

    @Test func mananaReplansTheReminderForTomorrow() async throws {
        let (store, center, task) = try await wired(interval: 7)
        let occurrence = task.nextDueDate
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: occurrence)!
        _ = await TaskNotificationHandler.handle(
            actionIdentifier: "task.snooze", userInfo: info(task, occurrence: occurrence), store: store)
        let last = center.added.last { $0.id == "task.\(task.id.uuidString)" }
        #expect(last?.userInfo["occurrence"] == String(Int(tomorrow.timeIntervalSince1970)))
    }

    @Test func hechoOnRecurringTaskSchedulesTheNextOccurrence() async throws {
        let (store, center, task) = try await wired(interval: 7)
        let occurrence = task.nextDueDate
        _ = await TaskNotificationHandler.handle(
            actionIdentifier: "task.done", userInfo: info(task, occurrence: occurrence), store: store)
        let next = try #require(store.householdTasks.first { $0.id == task.id }).nextDueDate
        #expect(next > occurrence)
        let last = center.added.last { $0.id == "task.\(task.id.uuidString)" }
        #expect(last?.userInfo["occurrence"] == String(Int(next.timeIntervalSince1970)))
    }
}
