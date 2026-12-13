import Foundation

enum TaskIntentOutcome: Equatable {
    case completed(TaskCompletion.Result)
    case snoozed(until: Date)
    /// The task's due date is no longer the occurrence the caller meant to act on (another
    /// device completed, snoozed or rescheduled it). Nothing was written.
    case changedElsewhere
    case taskNotFound
}

/// Single path for completing or snoozing a task from outside the main UI (notification
/// actions, the Siri complete-task intent). Mirrors `ShoppingIntentActions`; the caller
/// runs `finish` afterwards.
@MainActor enum TaskIntentActions {
    /// `expectedDueDate` is the `nextDueDate` the caller saw when it offered the action
    /// (notification payload, widget snapshot). Only whole-second precision matters: both
    /// sides are floored to seconds, since persistence rounds fractions away.
    static func complete(taskID: UUID, expectedDueDate: Date, store: SupabaseStore,
                         pullTimeout: Duration = .seconds(3)) async throws -> TaskIntentOutcome {
        guard let task = try await freshTask(taskID, store: store, pullTimeout: pullTimeout) else {
            return .taskNotFound
        }
        guard sameOccurrence(task.nextDueDate, expectedDueDate) else { return .changedElsewhere }
        let plan = store.completionPlan(for: task)
        try await store.saveTaskLocally(plan.updatedTask)
        if let product = plan.updatedProduct { try await store.saveProductLocally(product) }
        return .completed(plan.result)
    }

    static func snooze(taskID: UUID, expectedDueDate: Date, store: SupabaseStore,
                       pullTimeout: Duration = .seconds(3)) async throws -> TaskIntentOutcome {
        guard let task = try await freshTask(taskID, store: store, pullTimeout: pullTimeout) else {
            return .taskNotFound
        }
        guard sameOccurrence(task.nextDueDate, expectedDueDate) else { return .changedElsewhere }
        let snoozed = task.snoozedByOneDay()
        try await store.saveTaskLocally(snoozed)
        return .snoozed(until: snoozed.nextDueDate)
    }

    static func finish(store: SupabaseStore, pushTimeout: Duration = .seconds(4)) async {
        await ShoppingIntentActions.finish(store: store, pushTimeout: pushTimeout)
    }

    private static func sameOccurrence(_ a: Date, _ b: Date) -> Bool {
        a.timeIntervalSince1970.rounded(.down) == b.timeIntervalSince1970.rounded(.down)
    }

    private static func freshTask(_ id: UUID, store: SupabaseStore,
                                  pullTimeout: Duration) async throws -> HouseholdTask? {
        try await store.prepareForIntent()
        try await store.pullTasksAndStock(timeout: pullTimeout)
        return store.householdTasks.first { $0.id == id }
    }
}
