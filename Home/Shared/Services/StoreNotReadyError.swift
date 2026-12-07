import Foundation

nonisolated struct StoreNotReadyError: LocalizedError {
    var errorDescription: String? { "The store is not ready." }
}
