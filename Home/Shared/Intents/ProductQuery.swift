import AppIntents

struct ProductQuery: EntityStringQuery {
    @AppDependency var store: SupabaseStore

    func entities(matching string: String) async throws -> [ProductEntity] {
        try await ProductLookup.entities(matching: string, store: store)
    }

    func entities(for identifiers: [String]) async throws -> [ProductEntity] {
        try await ProductLookup.entities(for: identifiers, store: store)
    }

    func suggestedEntities() async throws -> [ProductEntity] {
        try await ProductLookup.suggested(store: store)
    }
}
