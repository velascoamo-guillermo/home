import AppIntents

struct CasitaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToShoppingListIntent(),
            phrases: [
                "Add to the shopping list in \(.applicationName)",
                "Add \(\.$product) to the shopping list in \(.applicationName)",
                "Add \(\.$product) in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource("Add to Shopping List", table: "Intents"),
            systemImageName: "cart.badge.plus")
        AppShortcut(
            intent: ReadShoppingListIntent(),
            phrases: [
                "What's on the shopping list in \(.applicationName)",
                "Read the shopping list in \(.applicationName)",
                "What do we need to buy in \(.applicationName)",
            ],
            shortTitle: LocalizedStringResource("Read Shopping List", table: "Intents"),
            systemImageName: "list.bullet")
    }
}
