import Foundation

enum SearchResultsValue {
    static func text(count: Int, locale: Locale = .current) -> String {
        var resource = LocalizedStringResource("\(count) results", table: "SearchResults")
        resource.locale = locale
        return String(localized: resource)
    }
}
