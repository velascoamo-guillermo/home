import Testing
import Foundation
@testable import Casita

@Suite @MainActor struct AddToShoppingListIntentTests {
    private func makeStore(_ products: [StockProduct]) async throws -> SupabaseStore {
        let store = await BudgetFixtures.makeStore(syncEnabled: false)
        for p in products { try await store.saveProductLocally(p) }
        return store
    }

    private func intent(_ entity: ProductEntity) -> AddToShoppingListIntent {
        var intent = AddToShoppingListIntent()
        intent.product = entity
        return intent
    }

    @Test func addedDialog() async throws {
        let leche = StockProduct(name: "Leche", level: .full)
        let store = try await makeStore([leche])
        let dialog = try await intent(ProductEntity(product: leche)).run(store: store)
        #expect(spanish(dialog) == "He añadido Leche a la compra.")
    }

    @Test func alreadyDialog() async throws {
        let leche = StockProduct(name: "Leche", level: .out)
        let store = try await makeStore([leche])
        let dialog = try await intent(ProductEntity(product: leche)).run(store: store)
        #expect(spanish(dialog) == "Leche ya estaba en la compra.")
    }

    @Test func createdDialog() async throws {
        let store = try await makeStore([])
        let dialog = try await intent(ProductEntity(newProductNamed: "Aguacate")).run(store: store)
        #expect(spanish(dialog) == "He creado Aguacate y lo he añadido a la compra.")
    }

    @Test func worksWhenLocked() {
        #expect(AddToShoppingListIntent.authenticationPolicy == .alwaysAllowed)
        #expect(AddToShoppingListIntent.openAppWhenRun == false)
    }
}
