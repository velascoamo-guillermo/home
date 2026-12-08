import AppIntents
import Foundation

struct AddToShoppingListIntent: AppIntent {
    static let title = LocalizedStringResource("Add to Shopping List", table: "Intents")
    static let description = IntentDescription(
        LocalizedStringResource("Adds a product to the shopping list.", table: "Intents"))
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let openAppWhenRun = false

    @Parameter(
        title: LocalizedStringResource("Product", table: "Intents"),
        requestValueDialog: IntentDialog(LocalizedStringResource("What should I add to the shopping list?", table: "Intents")))
    var product: ProductEntity

    @AppDependency var store: SupabaseStore

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            return .result(dialog: IntentDialog(try await run(store: store)))
        } catch ShoppingIntentError.emptyName {
            throw $product.needsValueError()
        } catch {
            return .result(dialog: IntentDialog(LocalizedStringResource("I couldn't open Casita's data.", table: "Intents")))
        }
    }

    func run(store: SupabaseStore) async throws -> LocalizedStringResource {
        let outcome = try await ShoppingIntentActions.add(product, store: store)
        await ShoppingIntentActions.finish(store: store)
        return outcome.dialog
    }
}
