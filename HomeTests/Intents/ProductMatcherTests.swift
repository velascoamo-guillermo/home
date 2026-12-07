import Testing
import Foundation
@testable import Casita

@Suite struct ProductMatcherTests {
    private let leche = StockProduct(name: "Leche", level: .full)
    private let lecheDup = StockProduct(name: "Leche", level: .low)
    private let lecheEntera = StockProduct(name: "Leche entera", level: .full)
    private let lecheDesnatada = StockProduct(name: "Leche desnatada", level: .full)
    private let platano = StockProduct(name: "Plátano", level: .full)

    @Test func normalizeFoldsCaseDiacriticsAndWhitespace() {
        #expect(ProductMatcher.normalize("  Plátano  ") == "platano")
        #expect(ProductMatcher.normalize("LECHE   Entera") == "leche entera")
    }

    @Test func exactMatchWins() {
        #expect(ProductMatcher.match("leche", in: [leche, lecheEntera]) == .exact(leche))
        #expect(ProductMatcher.match("platano", in: [platano]) == .exact(platano))
    }

    @Test func partialMatchesSortedByName() {
        #expect(ProductMatcher.match(" leche ", in: [lecheEntera, lecheDesnatada]) == .partial([lecheDesnatada, lecheEntera]))
    }

    @Test func twoExactMatchesDisambiguate() {
        #expect(ProductMatcher.match("leche", in: [leche, lecheDup]) == .partial([leche, lecheDup]))
    }

    @Test func noMatchAndEmptyInput() {
        #expect(ProductMatcher.match("aguacate", in: [leche]) == .none)
        #expect(ProductMatcher.match("   ", in: [leche]) == .none)
    }

    @Test func pluralsAreNotHandled() {
        #expect(ProductMatcher.match("leches", in: [leche]) == .none)
    }
}
