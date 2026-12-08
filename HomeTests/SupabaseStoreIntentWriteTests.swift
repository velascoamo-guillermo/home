import Testing
import Foundation
import Supabase
@testable import Casita

@Suite("SupabaseStore intent writes") @MainActor struct SupabaseStoreIntentWriteTests {
    @Test("pushPending drains the outbox when the remote answers")
    func drains() async throws {
        let store = await BudgetFixtures.makeStore(syncEnabled: true, gateway: InMemoryRemote())
        try await store.saveProductLocally(StockProduct(name: "Leche", level: .out, needed: true))
        await store.pushPending(timeout: .seconds(4))
        #expect(await store.pendingChangeCount() == 0)
    }

    // [RF-4]
    @Test("pushPending returns at the deadline with the change still queued", .timeLimit(.minutes(1)))
    func timesOut() async throws {
        let gw = makeHangingGateway()
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        let store = SupabaseStore(client: client, localURL: BudgetFixtures.tempURL(),
                                  syncEnabled: true, gateway: gw)
        try await store.prepareForIntent()
        try await store.saveProductLocally(StockProduct(name: "Leche", level: .out, needed: true))
        let start = ContinuousClock.now
        await store.pushPending(timeout: .milliseconds(300))
        // Must stay below the 4 s production default so a pushPending that ignores `timeout` fails (CI slowest seen: 2.12 s).
        #expect(ContinuousClock.now - start < .milliseconds(3500))
        #expect(await store.pendingChangeCount() >= 1)
        await gw.release()
    }

    @Test("saveProductLocally updates memory and the outbox (coalesced) without the network")
    func savesLocally() async throws {
        let store = await BudgetFixtures.makeStore(syncEnabled: false)
        var milk = StockProduct(name: "Leche", level: .full)
        milk.updatedAt = .distantPast
        try await store.saveProductLocally(milk)
        milk.needed = true
        try await store.saveProductLocally(milk)
        let saved = try #require(store.stockProducts.first { $0.id == milk.id })
        #expect(saved.updatedAt > Date.now.addingTimeInterval(-60))
        #expect(store.stockProducts.filter { $0.id == milk.id }.map(\.needed) == [true])
        #expect(await store.pendingChangeCount() == 1)
    }

    @Test("saveProductLocally on an unprepared store throws instead of dropping the write")
    func throwsWhenNotReady() async {
        let store = SupabaseStore.makeTest()
        await #expect(throws: StoreNotReadyError.self) {
            try await store.saveProductLocally(StockProduct(name: "Leche", level: .out))
        }
    }
}
