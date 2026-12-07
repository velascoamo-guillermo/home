import Foundation

extension SupabaseStore {
    /// Drains the outbox but never waits past `timeout`. The push runs in an unstructured
    /// task and a timer races it through a stream, so a gateway that ignores cancellation
    /// cannot hold the caller (a task group would wait for it). Ops left behind stay queued.
    func pushPending(timeout: Duration) async {
        guard let sync = _sync else { return }
        let (done, signal) = AsyncStream<Void>.makeStream()
        let push = Task {
            try? await sync.push()
            signal.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            signal.finish()
        }
        for await _ in done {}
        timer.cancel()
        _ = push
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
}
