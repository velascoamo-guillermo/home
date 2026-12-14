import Foundation
import SwiftUI
import Supabase

// Drives the app in an isolated, network-free mode for XCUITest runs:
// temp-dir SQLite, no sync engine, deterministic fixtures.
enum UITestSupport {
    nonisolated static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitesting")
    }

    static let macSettingsPaneKey = "mac.settings.pane"

    /// Clears the persisted Settings pane so UI tests see a deterministic default,
    /// never the pane an earlier run or a developer's Mac left selected.
    static func resetMacSettingsPane(isActive: Bool = UITestSupport.isActive, defaults: UserDefaults = .standard) {
        guard isActive else { return }
        defaults.removeObject(forKey: macSettingsPaneKey)
    }

    /// Notification choices live in the standard defaults, so a UI-test launch starts clean unless
    /// `-uitest.keepNotificationPrefs YES` asks to carry them over (relaunch checks).
    static func resetNotificationPreferences(isActive: Bool = UITestSupport.isActive, defaults: UserDefaults = .standard) {
        guard isActive, !defaults.bool(forKey: "uitest.keepNotificationPrefs") else { return }
        NotificationPreferences.storedKeys.forEach { defaults.removeObject(forKey: $0) }
    }

    static let appearanceKey = "uitest.appearance"

    /// Colour scheme forced by the `-uitest.appearance light|dark` launch argument. The Mac app
    /// otherwise follows the system appearance, which `-AppleInterfaceStyle` does not reliably
    /// change under XCUITest. Always nil outside UI-test runs, so real users are unaffected.
    static func forcedColorScheme(isActive: Bool = UITestSupport.isActive, defaults: UserDefaults = .standard) -> ColorScheme? {
        guard isActive else { return nil }
        switch defaults.string(forKey: appearanceKey)?.lowercased() {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    static func makeStore() -> SupabaseStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("uitests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return SupabaseStore(
            client: SupabaseClient(
                supabaseURL: URL(string: "http://127.0.0.1")!,
                supabaseKey: "uitest",
                options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
            ),
            localURL: dir.appendingPathComponent("home.sqlite"),
            syncEnabled: false
        )
    }

    static func makeCalendarFeed() -> CalendarFeed {
        CalendarFeed(
            source: FakeCalendarSource.uiTestFixture(),
            selection: CalendarSelectionStore(
                defaults: UserDefaults(suiteName: "uitests-calendar-\(UUID().uuidString)") ?? .standard)
        )
    }

    static func seed(_ store: SupabaseStore) async {
        let milk = StockProduct(name: "Fixture Milk", level: .full)
        let coffee = StockProduct(name: "Fixture Coffee", level: .medium)
        let filters = StockProduct(name: "Fixture Filters", level: .out)
        try? await store.addProduct(milk)
        try? await store.addProduct(coffee)
        try? await store.addProduct(filters)

        var changeFilter = HouseholdTask(
            title: "Fixture Change Filter", intervalDays: 30,
            nextDueDate: Calendar.current.date(byAdding: .day, value: -3, to: .now) ?? .now)
        changeFilter.productId = filters.id
        let waterPlants = HouseholdTask(
            title: "Fixture Water Plants", intervalDays: 7,
            nextDueDate: Calendar.current.date(byAdding: .day, value: 2, to: .now) ?? .now)
        try? await store.addTask(changeFilter)
        try? await store.addTask(waterPlants)

        let lentejas = Meal(title: "Lentejas")
        try? await store.addMeal(lentejas)
        try? await store.addMeal(Meal(title: "Garbanzos"))

        let toby = Pet(name: "Toby", type: "Dog", breed: "Beagle")
        try? await store.addPet(toby)
        let vacuna = PetEvent(
            petId: toby.id, date: .now, title: "Vacuna", category: .vaccine, notes: ""
        )
        try? await store.addEvent(vacuna)

        try? await store.seedBudgetDefaults()
    }
}
