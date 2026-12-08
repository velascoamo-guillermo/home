import Foundation

nonisolated enum ShoppingAddOutcome: Equatable {
    case added(StockProduct)
    case alreadyOnList(StockProduct)
    case created(StockProduct)

    var product: StockProduct {
        switch self {
        case .added(let p), .alreadyOnList(let p), .created(let p): p
        }
    }

    var dialog: LocalizedStringResource {
        let name = product.name
        switch self {
        case .added: return LocalizedStringResource("Added \(name) to the shopping list.", table: "Intents")
        case .alreadyOnList: return LocalizedStringResource("\(name) was already on the shopping list.", table: "Intents")
        case .created: return LocalizedStringResource("Created \(name) and added it to the shopping list.", table: "Intents")
        }
    }
}
