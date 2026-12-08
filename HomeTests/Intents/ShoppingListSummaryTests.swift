import Testing
import Foundation
@testable import Casita

@Suite struct ShoppingListSummaryTests {
    private let es = Locale(identifier: "es")

    private func product(_ name: String, _ supermarket: Supermarket? = nil) -> StockProduct {
        StockProduct(name: name, level: .out, supermarket: supermarket)
    }

    @Test func emptyList() {
        #expect(spanish(ShoppingListSummary(products: []).dialog(locale: es)) == "La lista de la compra está vacía.")
    }

    @Test func plainListIsSortedAndJoined() {
        let summary = ShoppingListSummary(products: [product("Pan"), product("Leche"), product("Huevos")])
        #expect(spanish(summary.dialog(locale: es)) == "En la compra hay: Huevos, Leche y Pan.")
    }

    @Test func capsAtEightWithRemainder() {
        let eleven = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K"].map { product($0) }
        let summary = ShoppingListSummary(products: eleven)
        #expect(summary.names == ["A", "B", "C", "D", "E", "F", "G", "H"])
        #expect(summary.remaining == 3)
        #expect(spanish(summary.dialog(locale: es)) == "En la compra hay: A, B, C, D, E, F, G, H y 3 más.")
    }

    @Test func groupsBySupermarketWhenSmall() {
        let summary = ShoppingListSummary(products: [
            product("Pan", .mercadona), product("Huevos", .carrefour),
            product("Leche", .mercadona), product("Sal"),
        ])
        #expect(summary.names.isEmpty)
        #expect(summary.remaining == 0)
        #expect(summary.groups.map(\.supermarket) == [.carrefour, .mercadona, nil])
        #expect(spanish(summary.dialog(locale: es)) == "En Carrefour: Huevos. En Mercadona: Leche y Pan. Sin súper: Sal.")
    }

    @Test func singleSupermarketIsNotGrouped() {
        let summary = ShoppingListSummary(products: [product("Pan", .mercadona), product("Leche", .mercadona)])
        #expect(summary.groups.isEmpty)
        #expect(summary.names == ["Leche", "Pan"])
    }

    @Test func nineItemsAcrossTwoSupermarketsAreNotGrouped() {
        let items = (1...9).map { product("P\($0)", $0 % 2 == 0 ? .carrefour : .mercadona) }
        let summary = ShoppingListSummary(products: items)
        #expect(summary.groups.isEmpty)
        #expect(summary.names.count == 8)
        #expect(summary.remaining == 1)
    }

    private func inEnglish(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = Locale(identifier: "en")
        return String(localized: resource)
    }

    private func paths() -> [ShoppingListSummary] {
        let eleven = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K"].map { product($0) }
        return [
            ShoppingListSummary(products: []),
            ShoppingListSummary(products: [product("Pan"), product("Leche"), product("Huevos")]),
            ShoppingListSummary(products: eleven),
            ShoppingListSummary(products: [product("Pan", .mercadona), product("Huevos", .carrefour), product("Leche", .mercadona), product("Sal")]),
        ]
    }

    @Test func spanishReplyHasNoEnglishWordsWhateverResolvesIt() {
        for summary in paths() {
            let dialog = summary.dialog(locale: es)
            for text in [spanish(dialog), inEnglish(dialog)] {
                #expect(!text.contains(" and "), "\(text)")
                #expect(!text.contains(" more"), "\(text)")
                #expect(!text.contains("On the shopping"), "\(text)")
                #expect(!text.contains("No supermarket"), "\(text)")
            }
        }
    }

    @Test func englishReplyHasNoSpanishWordsWhateverResolvesIt() {
        let en = Locale(identifier: "en")
        for summary in paths() {
            let dialog = summary.dialog(locale: en)
            for text in [spanish(dialog), inEnglish(dialog)] {
                #expect(!text.contains(" y "), "\(text)")
                #expect(!text.contains(" más"), "\(text)")
                #expect(!text.contains("En la compra"), "\(text)")
                #expect(!text.contains("vacía"), "\(text)")
                #expect(!text.contains("Sin súper"), "\(text)")
            }
        }
    }

    @Test func englishPlainReply() {
        let en = Locale(identifier: "en")
        let text = spanish(ShoppingListSummary(products: [product("Pan"), product("Leche")]).dialog(locale: en))
        #expect(text == "On the shopping list: Leche and Pan.")
    }

    @Test func appLocaleFollowsMainBundleLocalization() {
        #expect(ShoppingListSummary.appLocale.identifier == (Bundle.main.preferredLocalizations.first ?? "en"))
    }
}
