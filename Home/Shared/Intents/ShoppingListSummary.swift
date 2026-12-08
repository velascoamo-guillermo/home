import Foundation

nonisolated struct ShoppingListSummary: Equatable {
    struct Group: Equatable {
        let supermarket: Supermarket?
        let names: [String]
    }

    static let spokenCap = 8

    static var appLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    let groups: [Group]
    let names: [String]
    let remaining: Int

    init(products: [StockProduct]) {
        let sorted = products.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let distinct = Set(sorted.map(\.supermarket))
        if sorted.count <= Self.spokenCap, distinct.count >= 2 {
            let order: [Supermarket?] = Supermarket.allCases.map { Optional($0) } + [nil]
            groups = order.compactMap { market in
                let names = sorted.filter { $0.supermarket == market }.map(\.name)
                return names.isEmpty ? nil : Group(supermarket: market, names: names)
            }
            names = []
            remaining = 0
        } else {
            groups = []
            names = sorted.prefix(Self.spokenCap).map(\.name)
            remaining = max(0, sorted.count - Self.spokenCap)
        }
    }

    func dialog(locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource(stringLiteral: text(locale: locale))
    }

    private func text(locale: Locale) -> String {
        if groups.isEmpty && names.isEmpty {
            return resolve(LocalizedStringResource("The shopping list is empty.", table: "Intents"), locale)
        }
        if groups.isEmpty {
            var items = names
            if remaining > 0 { items.append(resolve(LocalizedStringResource("\(remaining) more", table: "Intents"), locale)) }
            let list = items.formatted(.list(type: .and).locale(locale))
            return resolve(LocalizedStringResource("On the shopping list: \(list).", table: "Intents"), locale)
        }
        let sentences = groups.map { group -> String in
            let list = group.names.formatted(.list(type: .and).locale(locale))
            guard let market = group.supermarket else {
                return resolve(LocalizedStringResource("No supermarket: \(list).", table: "Intents"), locale)
            }
            return resolve(LocalizedStringResource("At \(market.displayName): \(list).", table: "Intents"), locale)
        }
        return sentences.joined(separator: " ")
    }

    private func resolve(_ resource: LocalizedStringResource, _ locale: Locale) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}
