import Testing
import Foundation
import Supabase
@testable import Casita

@Suite @MainActor struct ProductLookupTests {
    private func unloadedStore(url: URL) -> SupabaseStore {
        let client = SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        )
        return SupabaseStore(client: client, localURL: url, syncEnabled: false)
    }

    private func store(with products: [StockProduct]) async throws -> SupabaseStore {
        let url = BudgetFixtures.tempURL()
        try await LocalStore(url: url).upsert(products, enqueue: false)
        return unloadedStore(url: url)
    }

    @Test("a cold, never-loaded store still finds the existing product")
    func coldStoreFindsExisting() async throws {
        let leche = StockProduct(name: "Leche", level: .full)
        let cold = try await store(with: [leche])
        let result = try await ProductLookup.entities(matching: "leche", store: cold)
        #expect(result.map(\.id) == [leche.id.uuidString])
    }

    @Test func partialOffersCreateNew() async throws {
        let entera = StockProduct(name: "Leche entera", level: .full)
        let desnatada = StockProduct(name: "Leche desnatada", level: .full)
        let s = try await store(with: [entera, desnatada])
        let result = try await ProductLookup.entities(matching: "leche", store: s)
        #expect(result.map(\.id) == [desnatada.id.uuidString, entera.id.uuidString, "new:Leche"])
    }

    @Test func noMatchCreatesSentenceCasedNew() async throws {
        let s = try await store(with: [StockProduct(name: "Leche", level: .full)])
        let result = try await ProductLookup.entities(matching: "  aguacate ", store: s)
        #expect(result == [ProductEntity(newProductNamed: "Aguacate")])
        #expect(result.first?.isNew == true)
        #expect(result.first?.stockProductID == nil)
    }

    @Test func emptyInputReturnsNothing() async throws {
        let s = try await store(with: [])
        #expect(try await ProductLookup.entities(matching: "  ", store: s).isEmpty)
    }

    @Test func resolvesIdsDroppingStale() async throws {
        let leche = StockProduct(name: "Leche", level: .full)
        let s = try await store(with: [leche])
        let result = try await ProductLookup.entities(
            for: [leche.id.uuidString, "new:Kiwi", UUID().uuidString], store: s)
        #expect(result.map(\.name) == ["Leche", "Kiwi"])
    }

    @Test func suggestedIsAllProductsByName() async throws {
        let s = try await store(with: [StockProduct(name: "Leche", level: .full),
                                       StockProduct(name: "Arroz", level: .full)])
        #expect(try await ProductLookup.suggested(store: s).map(\.name) == ["Arroz", "Leche"])
    }
}
