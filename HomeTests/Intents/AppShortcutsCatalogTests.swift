import Foundation
import Testing
@testable import Casita

@Suite struct AppShortcutsCatalogTests {
    @Test func twoShortcuts() {
        #expect(CasitaShortcuts.appShortcuts.count == 2)
    }

    @Test func spanishPhrasesNameTheApp() throws {
        let url = try #require(Bundle.main.url(
            forResource: "AppShortcuts", withExtension: "strings", subdirectory: nil, localization: "es"))
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
        #expect(table.count >= 6)
        #expect(table.values.allSatisfy { $0.contains("${applicationName}") })
        #expect(table["Add ${product} to the shopping list in ${applicationName}"]
                == "Añade ${product} a la compra en ${applicationName}")
    }
}
