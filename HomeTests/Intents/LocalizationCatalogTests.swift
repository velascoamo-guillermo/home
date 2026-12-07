import Foundation
import Testing
@testable import Casita

@Suite struct LocalizationCatalogTests {
    @Test func spanishIsAKnownLocalization() {
        #expect(Bundle.main.localizations.contains("es"))
    }

    @Test func resolvesIntentTitle() {
        #expect(spanish("Add to Shopping List") == "Añadir a la compra")
    }

    @Test func resolvesInterpolatedDialog() {
        let name = "Leche"
        #expect(spanish("Added \(name) to the shopping list.") == "He añadido Leche a la compra.")
    }
}
