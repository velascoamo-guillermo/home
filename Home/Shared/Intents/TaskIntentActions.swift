import Foundation

enum TaskIntentOutcome: Equatable {
    case completed(TaskCompletion.Result)
    case snoozed(until: Date)
    /// The task's due date is already past the occurrence the caller meant to act on:
    /// another device got there first. Nothing was written.
    case alreadyDone
    case taskNotFound
}

/// Single path for completing or snoozing a task from outside the main UI (notification
/// actions, the Siri complete-task intent). Mirrors `ShoppingIntentActions`; the caller
/// runs `finish` afterwards.
@MainActor enum TaskIntentActions {
    static func complete(taskID: UUID, expectedDueDate: Date, store: SupabaseStore,
                         pullTimeout: Duration = .seconds(3)) async throws -> TaskIntentOutcome {
        guard let task = try await freshTask(taskID, store: store, pullTimeout: pullTimeout) else {
            return .taskNotFound
        }
        guard task.nextDueDate <= expectedDueDate else { return .alreadyDone }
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
        guard task.nextDueDate <= expectedDueDate else { return .alreadyDone }
        let snoozed = task.snoozedByOneDay()
        try await store.saveTaskLocally(snoozed)
        return .snoozed(until: snoozed.nextDueDate)
    }

    static func finish(store: SupabaseStore, pushTimeout: Duration = .seconds(4)) async {
        await ShoppingIntentActions.finish(store: store, pushTimeout: pushTimeout)
    }

    private static func freshTask(_ id: UUID, store: SupabaseStore,
                                  pullTimeout: Duration) async throws -> HouseholdTask? {
        try await store.prepareForIntent()
        await store.pullTasksAndStock(timeout: pullTimeout)
        return store.householdTasks.first { $0.id == id }
    }
}
