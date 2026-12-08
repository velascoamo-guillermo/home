import AppIntents
import Foundation

@MainActor enum ShoppingIntentActions {
    static func add(_ entity: ProductEntity, store: SupabaseStore) async throws -> ShoppingAddOutcome {
        try await store.prepareForIntent()

        if let id = entity.stockProductID, let existing = store.stockProducts.first(where: { $0.id == id }) {
            return try await markNeeded(existing, store: store)
        }

        let name = displayName(entity.isNew ? String(entity.id.dropFirst(ProductEntity.newIDPrefix.count)) : entity.name)
        if case .exact(let existing) = ProductMatcher.match(name, in: store.stockProducts) {
            return try await markNeeded(existing, store: store)
        }
        guard let created = ShoppingSession.quickAddProduct(named: name) else { throw ShoppingIntentError.emptyName }
        try await store.saveProductLocally(created)
        if !UITestSupport.isActive { CasitaShortcuts.updateAppShortcutParameters() }
        return .created(created)
    }

    static func finish(store: SupabaseStore, pushTimeout: Duration = .seconds(4)) async {
        await store.pushPending(timeout: pushTimeout)
        WidgetSnapshotWriter.write(from: store)
    }

    private static func markNeeded(_ product: StockProduct, store: SupabaseStore) async throws -> ShoppingAddOutcome {
        if product.isOnShoppingList { return .alreadyOnList(product) }
        var updated = product
        updated.needed = true
        try await store.saveProductLocally(updated)
        return .added(updated)
    }

    private static func displayName(_ raw: String) -> String {
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = collapsed.first else { return "" }
        return first.uppercased() + collapsed.dropFirst()
    }
}
