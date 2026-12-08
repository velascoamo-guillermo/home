import Foundation

nonisolated enum ProductMatcher {
    private static let separators: Set<Character> = ["-", ".", ",", "'", "’"]

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .split(whereSeparator: { $0.isWhitespace || separators.contains($0) })
            .joined(separator: " ")
    }

    static func match(_ spoken: String, in products: [StockProduct]) -> ProductMatch {
        let needle = normalize(spoken)
        guard !needle.isEmpty else { return .none }
        let normalized = products.map { ($0, normalize($0.name)) }
        let exact = normalized.filter { $0.1 == needle }.map(\.0)
        if exact.count == 1, let only = exact.first { return .exact(only) }
        let partial = normalized.filter { $0.1.contains(needle) }.map(\.0)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return partial.isEmpty ? .none : .partial(partial)
    }
}
