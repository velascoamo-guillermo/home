import AppIntents
import Foundation

struct ReadShoppingListIntent: AppIntent {
    static let title = LocalizedStringResource("Read Shopping List", table: "Intents")
    static let description = IntentDescription(LocalizedStringResource("Reads what is on the shopping list.", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let openAppWhenRun = false

    @AppDependency var store: SupabaseStore

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(try await run(store: store)))
    }

    @MainActor func run(store: SupabaseStore, locale: Locale = ShoppingListSummary.appLocale) async throws -> LocalizedStringResource {
        try await store.prepareForIntent()
        return ShoppingListSummary(products: store.shoppingList).dialog(locale: locale)
    }
}
