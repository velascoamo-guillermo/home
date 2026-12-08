import Testing
import Foundation
@testable import Casita

@Suite @MainActor struct ShoppingIntentActionsTests {
    private func makeStore(_ products: [StockProduct]) async throws -> (SupabaseStore, URL) {
        let url = BudgetFixtures.tempURL()
        let store = await BudgetFixtures.makeStore(syncEnabled: false, url: url)
        for p in products { try await store.saveProductLocally(p) }
        return (store, url)
    }

    @Test func existingNotOnListIsMarkedNeeded() async throws {
        let leche = StockProduct(name: "Leche", level: .full)
        let (store, url) = try await makeStore([leche])
        let outcome = try await ShoppingIntentActions.add(ProductEntity(product: leche), store: store)
        guard case .added(let p) = outcome else { Issue.record("expected .added, got \(outcome)"); return }
        #expect(p.id == leche.id)
        #expect(store.stockProducts.first { $0.id == leche.id }?.needed == true)
        let persisted = try await LocalStore(url: url).fetchAll(StockProduct.self)
        #expect(persisted.first { $0.id == leche.id }?.needed == true)
    }

    @Test func alreadyOnListWritesNothing() async throws {
        let leche = StockProduct(name: "Leche", level: .out)
        let (store, _) = try await makeStore([leche])
        let before = await store.pendingChangeCount()
        let outcome = try await ShoppingIntentActions.add(ProductEntity(product: leche), store: store)
        #expect(outcome == .alreadyOnList(store.stockProducts.first { $0.id == leche.id }!))
        #expect(await store.pendingChangeCount() == before)
    }

    @Test func unknownNameCreatesOne() async throws {
        let (store, _) = try await makeStore([])
        let outcome = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: "Aguacate"), store: store)
        guard case .created(let p) = outcome else { Issue.record("expected .created"); return }
        #expect(p.name == "Aguacate")
        #expect(p.level == .out)
        #expect(p.needed)
        #expect(store.stockProducts.filter { $0.name == "Aguacate" }.count == 1)
    }

    @Test("a 'new' entity whose name now exists reuses the product")
    func newEntityReusesExactMatch() async throws {
        let (store, _) = try await makeStore([StockProduct(name: "Aguacate", level: .full)])
        let outcome = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: "aguacate"), store: store)
        guard case .added(let p) = outcome else { Issue.record("expected .added, got \(outcome)"); return }
        #expect(p.name == "Aguacate")
        #expect(store.stockProducts.filter { ProductMatcher.normalize($0.name) == "aguacate" }.count == 1)
    }

    @Test("punctuation variants do not duplicate")
    func punctuationDoesNotDuplicate() async throws {
        let (store, _) = try await makeStore([StockProduct(name: "Coca-Cola", level: .full)])
        _ = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: "coca cola"), store: store)
        #expect(store.stockProducts.count == 1)
    }

    @Test("saying a new item twice does not duplicate it")
    func twiceIsIdempotent() async throws {
        let (store, _) = try await makeStore([])
        let first = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: "Kiwi"), store: store)
        guard case .created = first else { Issue.record("expected .created"); return }
        let second = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: "Kiwi"), store: store)
        guard case .alreadyOnList = second else { Issue.record("expected .alreadyOnList"); return }
        #expect(store.stockProducts.filter { ProductMatcher.normalize($0.name) == "kiwi" }.count == 1)
    }

    @Test func staleExistingIdFallsBackToName() async throws {
        let ghost = StockProduct(name: "Fantasma", level: .full)
        let (store, _) = try await makeStore([])
        let outcome = try await ShoppingIntentActions.add(ProductEntity(product: ghost), store: store)
        guard case .created(let p) = outcome else { Issue.record("expected .created"); return }
        #expect(p.name == "Fantasma")
        #expect(p.id != ghost.id)
    }

    @Test func newNameIsTrimmedCollapsedAndCapitalized() async throws {
        let (store, _) = try await makeStore([])
        let outcome = try await ShoppingIntentActions.add(
            ProductEntity(newProductNamed: "  pan \n  de   molde "), store: store)
        #expect(outcome.product.name == "Pan de molde")
    }

    @Test func blankNameThrows() async throws {
        let (store, _) = try await makeStore([])
        for blank in ["   ", "", "\n\t"] {
            await #expect(throws: ShoppingIntentError.emptyName) {
                _ = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: blank), store: store)
            }
        }
        await #expect(throws: ShoppingIntentError.emptyName) {
            _ = try await ShoppingIntentActions.add(ProductEntity(newProductNamed: ""), store: store)
        }
        #expect(store.stockProducts.isEmpty)
    }

    @Test func finishWithOfflineStoreCompletes() async throws {
        let (store, _) = try await makeStore([])
        await ShoppingIntentActions.finish(store: store, pushTimeout: .milliseconds(200))
    }
}
