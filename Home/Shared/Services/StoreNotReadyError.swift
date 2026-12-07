import Foundation

nonisolated struct StoreNotReadyError: LocalizedError {
    var errorDescription: String? {
        String(localized: "Casita isn't ready yet. Open the app and try again.", table: "Intents")
    }
}
