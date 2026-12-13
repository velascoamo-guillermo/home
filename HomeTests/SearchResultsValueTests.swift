import Testing
import Foundation
@testable import Casita

@Suite("SearchResultsValue") @MainActor struct SearchResultsValueTests {
    private let en = Locale(identifier: "en")
    private let es = Locale(identifier: "es")

    @Test("English plural forms")
    func english() {
        #expect(SearchResultsValue.text(count: 0, locale: en) == "0 results")
        #expect(SearchResultsValue.text(count: 1, locale: en) == "1 result")
        #expect(SearchResultsValue.text(count: 3, locale: en) == "3 results")
    }

    @Test("Spanish plural forms")
    func spanish() {
        #expect(SearchResultsValue.text(count: 1, locale: es) == "1 resultado")
        #expect(SearchResultsValue.text(count: 2, locale: es) == "2 resultados")
    }
}
