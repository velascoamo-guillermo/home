import Foundation
import Testing
@testable import Casita

@Suite struct LocalizationCatalogTests {
    static let catalog: [(key: String, es: String)] = [
        ("Product", "Producto"),
        ("Create “%@”", "Crear «%@»"),
        ("Add to Shopping List", "Añadir a la compra"),
        ("Adds a product to the shopping list.", "Añade un producto a la lista de la compra."),
        ("What should I add to the shopping list?", "¿Qué añado a la compra?"),
        ("Added %@ to the shopping list.", "He añadido %@ a la compra."),
        ("%@ was already on the shopping list.", "%@ ya estaba en la compra."),
        ("Created %@ and added it to the shopping list.", "He creado %@ y lo he añadido a la compra."),
        ("Read Shopping List", "Leer la compra"),
        ("Reads what is on the shopping list.", "Lee lo que hay en la lista de la compra."),
        ("The shopping list is empty.", "La lista de la compra está vacía."),
        ("On the shopping list: %@.", "En la compra hay: %@."),
        ("%lld more", "%lld más"),
        ("At %@: %@.", "En %@: %@."),
        ("No supermarket: %@.", "Sin súper: %@."),
        ("I couldn't open Casita's data.", "No he podido abrir los datos de Casita."),
        ("Casita isn't ready yet. Open the app and try again.", "Casita aún no está lista. Abre la app y vuelve a intentarlo."),
    ]

    @Test func spanishIsAKnownLocalization() {
        #expect(Bundle.main.localizations.contains("es"))
    }

    @Test func resolvesIntentTitle() {
        #expect(spanish(LocalizedStringResource("Add to Shopping List", table: "Intents")) == "Añadir a la compra")
    }

    @Test func resolvesInterpolatedDialog() {
        let name = "Leche"
        #expect(spanish(LocalizedStringResource("Added \(name) to the shopping list.", table: "Intents")) == "He añadido Leche a la compra.")
    }

    @Test func defaultTableDoesNotLocalizeExistingUILiterals() {
        #expect(spanish(LocalizedStringResource("Product")) == "Product")
    }

    @Test(arguments: catalog)
    func intentsTableHasExactSpanishValue(entry: (key: String, es: String)) throws {
        let path = try #require(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let value = bundle.localizedString(forKey: entry.key, value: "MISSING", table: "Intents")
        #expect(value == entry.es)
    }
}
