import Testing
import Foundation
import Supabase
@testable import Casita

actor HangingPullGateway: RemoteGateway {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private(set) var pullCalls = 0
    private(set) var pushCalls = 0
    func push(kind: OutboxOpKind, table: String, payload: Data) async throws {
        pushCalls += 1
        await withCheckedContinuation { continuations.append($0) }
    }
    func pull(table: String, since: Date?) async throws -> [Data] {
        pullCalls += 1
        await withCheckedContinuation { continuations.append($0) }
        return []
    }
    func release() {
        continuations.forEach { $0.resume() }
        continuations.removeAll()
    }
}

@Suite("TaskIntentActions") @MainActor struct TaskIntentActionsTests {
    private let due = BudgetFixtures.date(2026, 12, 10)

    private func fixtures() -> (HouseholdTask, StockProduct) {
        let product = StockProduct(name: "Detergente", level: .full)
        let task = HouseholdTask(title: "Lavar", intervalDays: 7, nextDueDate: due, productId: product.id)
        return (task, product)
    }

    /// Local replica holds the task as the stale caller saw it; the remote already advanced it.
    private func seed(_ store: SupabaseStore, task: HouseholdTask, product: StockProduct) async throws {
        let local = try #require(store._local)
        try await local.upsert([task], enqueue: false)
        try await local.upsert([product], enqueue: false)
        store.householdTasks = [task]
        store.stockProducts = [product]
    }

    private func unloadedStore(gateway: any RemoteGateway) -> SupabaseStore {
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        return SupabaseStore(client: client, localURL: BudgetFixtures.tempURL(),
                             syncEnabled: true, gateway: gateway)
    }

    private func push<T: SyncableEntity>(_ entity: T, to remote: InMemoryRemote, table: String) async throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try await remote.push(kind: .update, table: table, payload: encoder.encode(entity))
    }

    private func syncedStore(_ remote: InMemoryRemote) async throws -> SupabaseStore {
        let store = await BudgetFixtures.makeStore(syncEnabled: true, gateway: remote)
        try await BudgetFixtures.waitUntil(timeout: .seconds(10)) { store.seedCompleted }
        return store
    }

    @Test("a remote completion that already advanced nextDueDate yields .changedElsewhere and leaves the product alone")
    func changedElsewhere() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)
        var advanced = task
        advanced.nextDueDate = Calendar.current.date(byAdding: .day, value: 7, to: due)!
        try await push(advanced, to: remote, table: HouseholdTask.tableName)
        let opsBefore = await store.pendingChangeCount()

        let outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)

        #expect(outcome == .changedElsewhere)
        #expect(store.stockProducts.first { $0.id == product.id }?.level == .full)
        #expect(store.householdTasks.first { $0.id == task.id }?.nextDueDate == advanced.nextDueDate)
        #expect(await store.pendingChangeCount() == opsBefore)
    }

    @Test("expectedDueDate rounded to whole seconds still matches a fractional in-memory due date")
    func secondsRounding() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        store.reachability.onlineOverride = false
        let (base, product) = fixtures()
        var task = base
        task.nextDueDate = due.addingTimeInterval(0.7)
        try await seed(store, task: task, product: product)

        let outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)
        #expect(outcome == .completed(.consumed))
        #expect(store.stockProducts.first { $0.id == product.id }?.level == product.level.steppedDown())
    }

    @Test("another phone snoozed the task: no write and the product is untouched")
    func snoozedElsewhere() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)
        try await push(task.snoozedByOneDay(), to: remote, table: HouseholdTask.tableName)
        let opsBefore = await store.pendingChangeCount()

        let outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)
        #expect(outcome == .changedElsewhere)
        #expect(store.stockProducts.first { $0.id == product.id }?.level == product.level)
        #expect(await store.pendingChangeCount() == opsBefore)
    }

    @Test("a one-off completed early elsewhere (remote due date earlier) is not completed twice")
    func oneOffCompletedEarlyElsewhere() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        let product = StockProduct(name: "Detergente", level: .full)
        let task = HouseholdTask(title: "Una vez", intervalDays: 0, nextDueDate: due, productId: product.id)
        try await seed(store, task: task, product: product)
        var early = task
        early.nextDueDate = due.addingTimeInterval(-3 * 86_400)
        try await push(early, to: remote, table: HouseholdTask.tableName)
        let opsBefore = await store.pendingChangeCount()

        let outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)
        #expect(outcome == .changedElsewhere)
        #expect(store.stockProducts.first { $0.id == product.id }?.level == product.level)
        #expect(await store.pendingChangeCount() == opsBefore)
    }

    @Test("a normal completion steps the product down once and the outbox drains on finish")
    func completesOnceAndDrains() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)

        let outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)
        #expect(outcome == .completed(.consumed))
        #expect(store.stockProducts.first { $0.id == product.id }?.level == product.level.steppedDown())
        #expect((store.householdTasks.first { $0.id == task.id }?.nextDueDate ?? .distantPast) > due)

        await TaskIntentActions.finish(store: store)
        #expect(await store.pendingChangeCount() == 0)
        #expect(await remote.rowCount(HouseholdTask.tableName) == 1)
        let rows = try await remote.pull(table: StockProduct.tableName, since: nil)
        let remoteProduct = try SyncDateCoding.makeDecoder().decode(StockProduct.self, from: try #require(rows.first))
        #expect(remoteProduct.level == product.level.steppedDown())
    }

    @Test("snooze moves the task one day and queues the write; a stale snooze is .changedElsewhere")
    func snooze() async throws {
        let remote = InMemoryRemote()
        let store = try await syncedStore(remote)
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)

        let outcome = try await TaskIntentActions.snooze(taskID: task.id, expectedDueDate: due, store: store)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: due)!
        #expect(outcome == .snoozed(until: tomorrow))

        // The same stale occurrence again (e.g. a second tap on the old notification) is a no-op.
        let again = try await TaskIntentActions.snooze(taskID: task.id, expectedDueDate: due, store: store)
        #expect(again == .changedElsewhere)
        #expect(store.householdTasks.first { $0.id == task.id }?.nextDueDate == tomorrow)
    }

    @Test("unknown task id reports .taskNotFound")
    func notFound() async throws {
        let store = await BudgetFixtures.makeStore(syncEnabled: false)
        let outcome = try await TaskIntentActions.complete(taskID: UUID(), expectedDueDate: due, store: store)
        #expect(outcome == .taskNotFound)
    }

    @Test("offline completion skips the pull, stays queued, and finish returns within its timeout",
          .timeLimit(.minutes(1)))
    func offline() async throws {
        let gw = HangingPullGateway()
        let store = unloadedStore(gateway: gw)
        try await store.prepareForIntent()
        store.reachability.onlineOverride = false
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)

        // No wall-clock budget: runner speed is not a signal. The pull is proven skipped by the gateway
        // never being asked, and the push time-box by finish returning at all while the gateway hangs
        // (otherwise the test hits its time limit).
        // Only the bounded calls are timed (after store open and seed, the slow part under CI load),
        // against a 15 s ceiling far above the 3 s / 4 s default boxes' real cost but below any regression.
        let clock = ContinuousClock()
        var outcome: TaskIntentOutcome?
        let completeTime = try await clock.measure {
            outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store)
        }
        #expect(outcome == .completed(.consumed))
        #expect(completeTime < .seconds(15))
        #expect(await gw.pullCalls == 0)
        let finishTime = await clock.measure {
            await TaskIntentActions.finish(store: store, pushTimeout: .milliseconds(300))
        }
        #expect(finishTime < .seconds(15))
        #expect(await gw.pushCalls >= 1)
        #expect(await store.pendingChangeCount() >= 2)
        await gw.release()
    }

    @Test("a hanging pull is abandoned at the pull timeout and the action proceeds on local data",
          .timeLimit(.minutes(1)))
    func pullTimeBoxed() async throws {
        let gw = HangingPullGateway()
        let store = unloadedStore(gateway: gw)
        try await store.prepareForIntent()
        store.reachability.onlineOverride = true
        let (task, product) = fixtures()
        try await seed(store, task: task, product: product)

        // The gateway pull never returns until released, so completing at all proves the time-box
        // (otherwise this hits its time limit). No wall-clock budget: runner speed is not a signal.
        let clock = ContinuousClock()
        var outcome: TaskIntentOutcome?
        let completeTime = try await clock.measure {
            outcome = try await TaskIntentActions.complete(taskID: task.id, expectedDueDate: due, store: store,
                                                           pullTimeout: .milliseconds(300))
        }
        #expect(outcome == .completed(.consumed))
        #expect(completeTime < .seconds(15))
        #expect(await gw.pullCalls >= 1)
        await gw.release()
    }
}
