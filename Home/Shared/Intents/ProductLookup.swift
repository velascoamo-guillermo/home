import Foundation

@MainActor enum ProductLookup {
    static func entities(matching spoken: String, store: SupabaseStore) async throws -> [ProductEntity] {
        try await store.prepareForIntent()
        switch ProductMatcher.match(spoken, in: store.stockProducts) {
        case .exact(let product):
            return [ProductEntity(product: product)]
        case .partial(let products):
            return products.map(ProductEntity.init(product:)) + newEntities(spoken)
        case .none:
            return newEntities(spoken)
        }
    }

    static func entities(for ids: [String], store: SupabaseStore) async throws -> [ProductEntity] {
        try await store.prepareForIntent()
        let byID = Dictionary(store.stockProducts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { id in
            if id.hasPrefix(ProductEntity.newIDPrefix) {
                return ProductEntity(newProductNamed: String(id.dropFirst(ProductEntity.newIDPrefix.count)))
            }
            return UUID(uuidString: id).flatMap { byID[$0] }.map(ProductEntity.init(product:))
        }
    }

    static func suggested(store: SupabaseStore) async throws -> [ProductEntity] {
        try await store.prepareForIntent()
        return store.stockProducts
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(ProductEntity.init(product:))
    }

    private static func newEntities(_ spoken: String) -> [ProductEntity] {
        let collapsed = spoken.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let first = collapsed.first else { return [] }
        return [ProductEntity(newProductNamed: first.uppercased() + collapsed.dropFirst())]
    }
}
