import Testing
import Foundation
@testable import Casita

actor SlowGateway: RemoteGateway {
    private var inFlight = 0
    private(set) var maxInFlight = 0
    private var pushed: [(table: String, payload: Data)] = []

    var pushedCount: Int { pushed.count }

    func push(kind: OutboxOpKind, table: String, payload: Data) async throws {
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        try? await Task.sleep(for: .milliseconds(50))
        pushed.append((table, payload))
        inFlight -= 1
    }

    func pull(table: String, since: Date?) async throws -> [Data] { [] }
}

nonisolated func makeHangingGateway() -> HangingGateway { HangingGateway() }

actor HangingGateway: RemoteGateway {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var released = false

    func push(kind: OutboxOpKind, table: String, payload: Data) async throws {
        guard !released else { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    func pull(table: String, since: Date?) async throws -> [Data] { [] }

    func release() {
        released = true
        continuations.forEach { $0.resume() }
        continuations.removeAll()
    }
}

@Suite("SyncEngine push serialization") @MainActor struct SyncEnginePushSerializationTests {
    private func make<G: RemoteGateway>(_ gateway: G) async throws -> (SyncEngine, LocalStore, G) {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("se-ser-\(UUID().uuidString).sqlite")
        let store = try await LocalStore(url: url)
        return (SyncEngine(local: store, gateway: gateway), store, gateway)
    }

    // [RF-3]
    @Test("concurrent sync and push never interleave or double-push")
    func serialized() async throws {
        let (engine, local, gw) = try await make(SlowGateway())
        try await local.upsert([StockProduct(name: "Leche", level: .full)], enqueue: true)
        try await local.upsert([StockProduct(name: "Pan", level: .full)], enqueue: true)
        async let a: Void = engine.sync(tables: [])
        async let b: Void = engine.push()
        _ = try await (a, b)
        #expect(await gw.maxInFlight == 1)
        #expect(await gw.pushedCount == 2)
        #expect(try await local.pendingOps().isEmpty)
    }
}
