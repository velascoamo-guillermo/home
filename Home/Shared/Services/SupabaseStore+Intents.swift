import Foundation

extension SupabaseStore {
    /// Drains the outbox but never waits past `timeout`. The push runs in an unstructured
    /// task and a timer races it through a stream, so a gateway that ignores cancellation
    /// cannot hold the caller (a task group would wait for it). Ops left behind stay queued.
    func pushPending(timeout: Duration) async {
        guard let sync = _sync else { return }
        let (done, signal) = AsyncStream<Void>.makeStream()
        Task {
            try? await sync.push()
            signal.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            signal.finish()
        }
        for await _ in done {}
        timer.cancel()
    }

    /// Local-only product write for App Intents: row + outbox op in one transaction, then memory.
    /// Throws instead of no-opping when the store was never opened, so a Siri reply can't claim a dropped write.
    func saveProductLocally(_ product: StockProduct) async throws {
        guard let local = _local else { throw StoreNotReadyError() }
        var p = product
        p.updatedAt = .now
        try await local.upsert([p], enqueue: true)
        if let index = stockProducts.firstIndex(where: { $0.id == p.id }) {
            stockProducts[index] = p
        } else {
            stockProducts.append(p)
        }
    }

    /// Local-only task write for App Intents (row + outbox op in one transaction, then memory).
    /// Unlike `updateTask` it never awaits a network sync, so the caller's `pushPending` owns the deadline.
    func saveTaskLocally(_ task: HouseholdTask) async throws {
        guard let local = _local else { throw StoreNotReadyError() }
        var t = task
        t.updatedAt = .now
        try await local.upsert([t], enqueue: true)
        if let index = householdTasks.firstIndex(where: { $0.id == t.id }) {
            householdTasks[index] = t
        } else {
            householdTasks.append(t)
        }
    }

    /// Time-boxed pull of the two tables a task action reads, then a local re-hydrate. Remote
    /// completions only arrive by pull, so this is the stale-action guard's freshness step.
    /// Skipped offline or without sync; a slow remote is abandoned at `timeout` (the pull keeps
    /// running detached and is idempotent) and the action proceeds on local data.
    func pullTasksAndStock(timeout: Duration) async throws {
        guard reachability.isOnline, let sync = _sync else { return }
        let (done, signal) = AsyncStream<Void>.makeStream()
        Task {
            for table in [HouseholdTask.tableName, StockProduct.tableName] {
                try? await sync.pull(table: table)
            }
            signal.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            signal.finish()
        }
        for await _ in done {}
        timer.cancel()
        try await hydrate()
    }
}
