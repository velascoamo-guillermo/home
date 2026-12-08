import Testing
import Foundation
import Supabase
@testable import Casita

@Suite @MainActor struct ReadShoppingListIntentTests {
    private func makeStore() async throws -> SupabaseStore {
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("rsl-\(UUID().uuidString).sqlite")
        let local = try await LocalStore(url: url)
        try await local.upsert([
            StockProduct(name: "Leche", level: .out),
            StockProduct(name: "Arroz", level: .full, needed: false),
        ], enqueue: false)
        return SupabaseStore(client: client, localURL: url, syncEnabled: false)
    }

    @Test func readsOnlyTheShoppingList() async throws {
        let store = try await makeStore()
        let dialog = try await ReadShoppingListIntent().run(store: store, locale: Locale(identifier: "es"))
        #expect(spanish(dialog) == "En la compra hay: Leche.")
    }

    @Test func worksWhenLocked() {
        #expect(ReadShoppingListIntent.authenticationPolicy == .alwaysAllowed)
        #expect(ReadShoppingListIntent.openAppWhenRun == false)
    }
}
