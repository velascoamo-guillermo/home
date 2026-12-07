import AppIntents
import Foundation

nonisolated struct ProductEntity: AppEntity, Equatable {
    static let newIDPrefix = "new:"

    let id: String
    let name: String

    var stockProductID: UUID? { isNew ? nil : UUID(uuidString: id) }
    var isNew: Bool { id.hasPrefix(Self.newIDPrefix) }

    init(product: StockProduct) {
        id = product.id.uuidString
        name = product.name
    }

    init(newProductNamed name: String) {
        id = Self.newIDPrefix + name
        self.name = name
    }

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Product", table: "Intents"))

    var displayRepresentation: DisplayRepresentation {
        if isNew {
            DisplayRepresentation(title: LocalizedStringResource("Create “\(name)”", table: "Intents"))
        } else {
            DisplayRepresentation(title: "\(name)")
        }
    }

    static let defaultQuery = ProductQuery()
}
