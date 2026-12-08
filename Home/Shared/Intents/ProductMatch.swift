nonisolated enum ProductMatch: Equatable {
    case exact(StockProduct)
    case partial([StockProduct])
    case none
}
