// HomeTests/SupabaseStorePrepareForIntentTests.swift
import Testing
import Foundation
import Supabase
@testable import Casita

@Suite("SupabaseStore prepareForIntent") @MainActor struct SupabaseStorePrepareForIntentTests {

    private func unloadedStore(url: URL, syncEnabled: Bool,
                               gateway: (any RemoteGateway)? = nil) -> SupabaseStore {
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        return SupabaseStore(client: client, localURL: url, syncEnabled: syncEnabled, gateway: gateway)
    }

    @Test("hydrates from local without the network")
    func hydratesLocally() async throws {
        let url = BudgetFixtures.tempURL()
        try await LocalStore(url: url).upsert([StockProduct(name: "Leche", level: .full)], enqueue: false)
        let gw = FakeGateway()
        let store = unloadedStore(url: url, syncEnabled: true, gateway: gw)
        try await store.prepareForIntent()
        #expect(store.stockProducts.map(\.name) == ["Leche"])
        #expect(await gw.pullSinces.isEmpty)
        #expect(store.isLoading == false)
        #expect(store.isObservingReconnect == false)
    }

    @Test("is idempotent: second call neither reopens nor re-hydrates")
    func idempotent() async throws {
        let store = unloadedStore(url: BudgetFixtures.tempURL(), syncEnabled: false)
        try await store.prepareForIntent()
        store.stockProducts.append(StockProduct(name: "InMemoryOnly", level: .full))
        try await store.prepareForIntent()
        #expect(store.localOpenCount == 1)
        #expect(store.stockProducts.contains { $0.name == "InMemoryOnly" })
    }

    @Test("concurrent prepare + loadAll open one LocalStore")
    func concurrentWithLoadAll() async throws {
        let store = unloadedStore(url: BudgetFixtures.tempURL(), syncEnabled: false)
        async let a: Void = store.prepareForIntent()
        async let b: Void = store.loadAll()
        _ = try await (a, b)
        #expect(store.localOpenCount == 1)
    }

    @Test("no-op after loadAll")
    func noOpAfterLoadAll() async throws {
        let store = unloadedStore(url: BudgetFixtures.tempURL(), syncEnabled: false)
        await store.loadAll()
        store.stockProducts.append(StockProduct(name: "InMemoryOnly", level: .full))
        try await store.prepareForIntent()
        #expect(store.localOpenCount == 1)
        #expect(store.stockProducts.contains { $0.name == "InMemoryOnly" })
    }

    @Test("a failed open is retried on the next call")
    func retriesAfterFailure() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("missing-\(UUID())")
        let store = unloadedStore(url: dir.appendingPathComponent("home.sqlite"), syncEnabled: false)
        await #expect(throws: (any Error).self) { try await store.prepareForIntent() }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await store.prepareForIntent()
        #expect(store.localOpenCount == 1)
    }

    // [RF-5]
    @Test("loadAll after an intent-first open still syncs and observes reconnects")
    func loadAllAfterPrepareSyncs() async throws {
        let gw = FakeGateway()
        let store = unloadedStore(url: BudgetFixtures.tempURL(), syncEnabled: true, gateway: gw)
        try await store.prepareForIntent()
        #expect(store.isObservingReconnect == false)
        await store.loadAll()
        #expect(store.isObservingReconnect)
        #expect(await gw.pullSinces.isEmpty == false)
    }
}
