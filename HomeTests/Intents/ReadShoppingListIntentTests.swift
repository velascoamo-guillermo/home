import Testing
import Foundation
import Supabase
@testable import Casita

@Suite @MainActor struct ReadShoppingListIntentTests {
    private func makeStore(url: URL) async throws -> SupabaseStore {
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        let local = try await LocalStore(url: url)
        try await local.upsert([
            StockProduct(name: "Leche", level: .out),
            StockProduct(name: "Arroz", level: .full, needed: false),
        ], enqueue: false)
        return SupabaseStore(client: client, localURL: url, syncEnabled: false)
    }

    private func tempURL() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rsl-\(UUID().uuidString).sqlite")
    }

    private func cleanUp(_ url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
    }

    @Test func readsOnlyTheShoppingList() async throws {
        let url = tempURL()
        defer { cleanUp(url) }
        let store = try await makeStore(url: url)
        let before = await store.pendingChangeCount()
        let dialog = try await ReadShoppingListIntent().run(store: store, locale: Locale(identifier: "es"))
        #expect(spanish(dialog) == "En la compra hay: Leche.")
        #expect(await store.pendingChangeCount() == before)
    }

    @Test func worksWhenLocked() {
        #expect(ReadShoppingListIntent.authenticationPolicy == .alwaysAllowed)
        #expect(ReadShoppingListIntent.openAppWhenRun == false)
    }
}
