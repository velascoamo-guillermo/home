#if os(iOS)
import XCTest

final class SmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchShowsSeededFixtures() throws {
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["Fixture Change Filter"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Fixture Standup"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["1 to buy"].exists)
        openAgendaDay(app, daysFromToday: 2)
        XCTAssertTrue(app.staticTexts["Fixture Water Plants"].waitForExistence(timeout: 10))
    }

    func testNewTaskDefaultsDueDateToOneMonth() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Tasks")
        XCTAssertTrue(app.buttons["Add task"].waitForExistence(timeout: 10))
        app.buttons["Add task"].tap()

        let picker = app.buttons["Date Picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateStyle = .medium
        let expected = formatter.string(
            from: Calendar.current.date(byAdding: .day, value: 30, to: .now)!)
        XCTAssertEqual(picker.value as? String, expected)

        let nameField = app.textFields["Name"].firstMatch
        nameField.tap()
        nameField.typeText("Fixture New Task")
        app.buttons["Save"].tap()

        XCTAssertTrue(app.staticTexts["Fixture New Task"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture Change Filter"].waitForExistence(timeout: 10))
    }

    func testCompleteTaskFromAgenda() throws {
        // Completing a recurring task advances nextDueDate by its 7-day interval,
        // so the row leaves the day it was due on and reappears exactly one week later.
        let app = launchApp()
        XCTAssertTrue(app.staticTexts["Fixture Change Filter"].waitForExistence(timeout: 15))
        openAgendaDay(app, daysFromToday: 2)
        let done = app.buttons["markDone-Fixture Water Plants"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        done.tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Fixture Water Plants"], timeout: 10))
        // Guards against a false pass: an accidentally presented edit sheet would also
        // hide the row from the day timeline behind it.
        XCTAssertFalse(app.buttons["Save"].exists)

        openAgendaDay(app, daysFromToday: 7)
        XCTAssertTrue(app.buttons["markDone-Fixture Water Plants"].waitForExistence(timeout: 10))
    }

    func testStockGaugeStepsDown() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")

        let gauge = app.descendants(matching: .any)["stockGauge-Fixture Coffee"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 10))
        XCTAssertEqual(gauge.label, "Fixture Coffee, Medium")
        XCTAssertEqual(gauge.elementType, .button)

        gauge.tap()
        XCTAssertTrue(waitForLabel(gauge, "Fixture Coffee, Low", timeout: 10))
        XCTAssertFalse(app.buttons["Save"].exists)
    }

    func testStockSwipeMarksBought() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")

        let gauge = app.descendants(matching: .any)["stockGauge-Fixture Filters"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 10))
        XCTAssertEqual(gauge.label, "Fixture Filters, Out")

        app.staticTexts["Fixture Filters"].firstMatch.swipeRight()
        let bought = app.buttons["Bought"]
        if bought.waitForExistence(timeout: 3) { bought.tap() }
        XCTAssertTrue(waitForLabel(gauge, "Fixture Filters, Full", timeout: 10))
    }

    func testStockChipsFilterByLevel() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")

        let outChip = app.buttons["Out 1"]
        XCTAssertTrue(outChip.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["All 3"].exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Low '")).firstMatch.exists)

        outChip.tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Fixture Milk"], timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture Filters"].exists)

        app.buttons["Out 1"].tap()
        XCTAssertTrue(app.staticTexts["Fixture Milk"].waitForExistence(timeout: 10))
    }

    func testStockSearchOpensFromDrawer() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")
        XCTAssertTrue(app.staticTexts["Fixture Milk"].waitForExistence(timeout: 10))
        let field = app.searchFields["Search stock"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Coffee")
        XCTAssertTrue(app.staticTexts["Fixture Coffee"].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Fixture Milk"], timeout: 10))
    }

    func testStockSearchCancelWithTextStillTypedResetsFilter() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")
        let milk = app.staticTexts["Fixture Milk"]
        XCTAssertTrue(milk.waitForExistence(timeout: 10))
        let field = app.searchFields["Search stock"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Coffee")
        XCTAssertTrue(waitForDisappearance(milk, timeout: 10))

        searchCloseButton(app, navTitle: "Stock").tap()
        XCTAssertTrue(milk.waitForExistence(timeout: 10), "list still filtered after cancel")
        // An empty search field reports its placeholder as value.
        XCTAssertTrue(waitForValue(app.searchFields["Search stock"], "Search stock", timeout: 5),
                      "field kept text after cancel")
    }

    func testStockSearchStaysDismissedAfterClose() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")
        XCTAssertTrue(app.staticTexts["Fixture Milk"].waitForExistence(timeout: 10))
        assertSearchStaysDismissed(app, navTitle: "Stock", field: "Search stock",
                                   typed: "Coffee", addButton: "Add product", visibleBefore: app.staticTexts["Fixture Milk"],
                                   resultsID: "stockSearchResults", expectedValue: "1 result")
    }

    func testMealsCatalogSearchStaysDismissedAfterClose() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Meals")
        let catalog = app.buttons["Catálogo"].firstMatch
        XCTAssertTrue(catalog.waitForExistence(timeout: 10))
        catalog.tap()
        // Navigation must have completed before looking up the seeded row.
        XCTAssertTrue(app.navigationBars["Catálogo"].waitForExistence(timeout: 10), "catalog screen did not open")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Lentejas")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        assertSearchStaysDismissed(app, navTitle: "Catálogo", field: "Buscar meal",
                                   typed: "Lent", addButton: "Nueva meal", visibleBefore: row,
                                   resultsID: "mealCatalogSearchResults", expectedValue: "1 result")
    }

    /// Close/Cancel button (label varies by OS), scoped to the nav bar first so keyboard keys never match.
    private func searchCloseButton(_ app: XCUIApplication, navTitle: String) -> XCUIElement {
        let labels = ["Close", "close", "Cancel", "Cancelar"]
        let inBar = app.navigationBars[navTitle].buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        if inBar.waitForExistence(timeout: 3) { return inBar }
        // No unscoped fallback: the drawer close button lives in the nav bar, so a miss is a real failure.
        XCTFail("search close/cancel button not found in the \(navTitle) nav bar")
        return inBar
    }

    private func waitFor(_ element: XCUIElement, _ format: String, _ args: CVarArg..., within seconds: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, arguments: getVaList(args)), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: seconds) == .completed
    }

    /// Slow runners can swallow the first tap or delay the keyboard: wait for real focus, re-tap once.
    private func focusSearchField(_ field: XCUIElement, app: XCUIApplication, cycle: Int) {
        field.tap()
        if !waitFor(field, "hasKeyboardFocus == true", within: 10) {
            field.tap()
        }
        XCTAssertTrue(waitFor(field, "hasKeyboardFocus == true", within: 15), "cycle \(cycle): search field not focused")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "cycle \(cycle): keyboard missing")
    }

    /// Waits for the rendered value instead of reading it immediately; retypes once if a keystroke was dropped.
    private func typeAndConfirm(_ text: String, into field: XCUIElement, cycle: Int) {
        field.typeText(text)
        // CI a11y snapshots can trail the rendered text by many seconds; retyping too early corrupts a correct field.
        if waitFor(field, "value == %@", text as NSString, within: 20) { return }
        if let current = field.value as? String, !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText(text)
        XCTAssertTrue(waitFor(field, "value == %@", text as NSString, within: 10),
                      "cycle \(cycle): typed text not rendered (value: \(String(describing: field.value)))")
    }

    /// Regression for #110: dismissing drawer search must stay dismissed, and reopening must give a
    /// working field (placeholder, clear/close button and rendered text), 3 times in a row.
    private func assertSearchStaysDismissed(_ app: XCUIApplication, navTitle: String, field fieldName: String,
                                            typed: String, addButton: String, visibleBefore: XCUIElement,
                                            resultsID: String, expectedValue: String) {
        let results = app.descendants(matching: .any).matching(identifier: resultsID)
        for cycle in 1...3 {
            let field = app.searchFields[fieldName]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "cycle \(cycle): field missing")
            focusSearchField(field, app: app, cycle: cycle)
            XCTAssertEqual(field.placeholderValue, fieldName, "cycle \(cycle): placeholder missing")
            typeAndConfirm(typed, into: field, cycle: cycle)
            // CI evidence (run 49141586293): the a11y tree kept the filtered-out row for minutes, so wait on the result count the list exposes.
            XCTAssertEqual(results.count, 1, "cycle \(cycle): \(resultsID) must match exactly one element")
            XCTAssertTrue(waitForValue(results.firstMatch, expectedValue, timeout: 20),
                          "cycle \(cycle): results value is \(String(describing: results.firstMatch.value)), expected '\(expectedValue)' after '\(typed)'")

            let clear = field.buttons["Clear text"]
            XCTAssertTrue(clear.waitForExistence(timeout: 5), "cycle \(cycle): clear button missing")
            clear.tap()
            XCTAssertTrue(visibleBefore.waitForExistence(timeout: 10))

            searchCloseButton(app, navTitle: navTitle).tap()

            XCTAssertTrue(app.navigationBars[navTitle].waitForExistence(timeout: 5), "cycle \(cycle): nav bar missing")
            XCTAssertTrue(waitForDisappearance(app.keyboards.firstMatch, timeout: 15), "cycle \(cycle): keyboard still up")
            let add = app.buttons[addButton]
            XCTAssertTrue(add.waitForExistence(timeout: 5), "cycle \(cycle): add button missing after dismiss")
            XCTAssertTrue(add.isHittable, "cycle \(cycle): add button not hittable after dismiss")
            XCTAssertTrue(app.searchFields[fieldName].waitForExistence(timeout: 5), "cycle \(cycle): field missing after dismiss")
            XCTAssertTrue(visibleBefore.waitForExistence(timeout: 5), "cycle \(cycle): list lost")
            // Settle window: a self re-focus shows up shortly after the close animation, so watch for 2s.
            XCTAssertFalse(waitFor(app.keyboards.firstMatch, "exists == true", within: 2), "cycle \(cycle): keyboard reappeared by itself")
            XCTAssertFalse(waitFor(app.searchFields[fieldName], "hasKeyboardFocus == true", within: 0.1), "cycle \(cycle): search field re-focused by itself")
        }
    }

    func testAddProductWithLevel() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")

        let add = app.buttons["Add product"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let name = app.textFields["Name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Fixture Soap")
        let low = app.segmentedControls.buttons["Low"]
        XCTAssertTrue(low.waitForExistence(timeout: 10))
        low.tap()
        app.buttons["Save"].tap()

        let gauge = app.descendants(matching: .any)["stockGauge-Fixture Soap"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 10))
        XCTAssertEqual(gauge.label, "Fixture Soap, Low")
    }

    func testDeletingProductAsksForConfirmation() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Stock")

        let row = app.staticTexts["Fixture Milk"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1.0)

        let deleteAction = app.buttons["Delete"]
        XCTAssertTrue(deleteAction.waitForExistence(timeout: 10))
        deleteAction.tap()

        let dialogTitle = app.staticTexts["Delete Fixture Milk?"]
        XCTAssertTrue(dialogTitle.waitForExistence(timeout: 10))
        // The confirmation renders as a compact anchored popover with only the
        // destructive action (no separate Cancel button); tapping the system
        // dismiss region behind it — the same gesture the popover teaches the
        // user — is how you back out.
        let dismissRegion = app.descendants(matching: .any)["PopoverDismissRegion"]
        XCTAssertTrue(dismissRegion.waitForExistence(timeout: 5))
        dismissRegion.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertTrue(waitForDisappearance(dialogTitle, timeout: 10))
        XCTAssertTrue(app.staticTexts["Fixture Milk"].waitForExistence(timeout: 10))
    }

    func testShoppingCheckOffAndFinish() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Shopping")

        let field = app.textFields["quickAddField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Fixture Sponge\n")

        let sponge = app.staticTexts["Fixture Sponge"].firstMatch
        XCTAssertTrue(sponge.waitForExistence(timeout: 10))
        sponge.tap()

        let finish = app.buttons["finishShopping"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertTrue(finish.label.contains("(1)"))
        finish.tap()
        XCTAssertTrue(waitForDisappearance(sponge, timeout: 10))
    }

    func testShoppingDeleteQuickAddedItemDoesNotCrash() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Shopping")

        let field = app.textFields["quickAddField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Fixture Eggs\n")

        let eggs = app.staticTexts["Fixture Eggs"].firstMatch
        XCTAssertTrue(eggs.waitForExistence(timeout: 10))
        eggs.swipeLeft()
        let deleteAction = app.buttons["Delete"].firstMatch
        XCTAssertTrue(deleteAction.waitForExistence(timeout: 10))
        deleteAction.tap()

        let confirm = app.buttons["Delete"].firstMatch
        XCTAssertTrue(app.staticTexts["Delete Fixture Eggs?"].waitForExistence(timeout: 10))
        confirm.tap()

        XCTAssertTrue(waitForDisappearance(eggs, timeout: 10))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(app.textFields["quickAddField"].exists)
    }

    func testHeaderChipsOpenTheirOwnScreens() throws {
        // The two header Chips share one List row; a hit-testing/row-tap conflict
        // could make a single tap fire both buttons. Verify each chip opens only
        // its own screen.
        let shoppingApp = launchApp()
        let itemsToBuy = shoppingApp.buttons["1 to buy"]
        XCTAssertTrue(itemsToBuy.waitForExistence(timeout: 15))
        itemsToBuy.tap()
        XCTAssertTrue(shoppingApp.textFields["quickAddField"].waitForExistence(timeout: 10))
        XCTAssertFalse(shoppingApp.buttons["Add task"].exists)

        let tasksApp = launchApp()
        let tasksChip = tasksApp.buttons.matching(
            NSPredicate(format: "label ENDSWITH 'task' OR label ENDSWITH 'tasks'")).firstMatch
        XCTAssertTrue(tasksChip.waitForExistence(timeout: 15))
        tasksChip.tap()
        XCTAssertTrue(tasksApp.buttons["Add task"].waitForExistence(timeout: 10))
        XCTAssertFalse(tasksApp.textFields["quickAddField"].exists)
    }

    func testCompletingLinkedTaskWithoutStockShowsAlert() throws {
        let app = launchApp()
        let done = app.buttons["markDone-Fixture Change Filter"]
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()

        let alert = app.alerts["Out of stock"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        XCTAssertTrue(alert.staticTexts.element(
            matching: NSPredicate(format: "label CONTAINS %@", "Fixture Filters")).exists)
        XCTAssertTrue(alert.buttons["View Shopping"].exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(waitForDisappearance(alert, timeout: 10))
    }

    func testDeniedNotificationsShowSettingsDeepLinkRow() throws {
        let app = launchApp(notificationAuth: "denied")
        openHubScreen(app, row: "Settings")
        let row = app.descendants(matching: .any)["notificationsDeniedRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Settings"].exists)
        XCTAssertTrue(app.switches["digestToggle"].exists)
    }

    func testAuthorizedNotificationsHideSettingsDeepLinkRow() throws {
        let app = launchApp(notificationAuth: "authorized")
        openHubScreen(app, row: "Settings")
        XCTAssertTrue(app.switches["digestToggle"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["notificationsDeniedRow"].exists)
    }

    func testCalendarsSettingsListsFixtureCalendar() throws {
        let app = launchApp()
        openHubScreen(app, row: "Settings")
        let calendarsRow = app.buttons["Calendars"]
        XCTAssertTrue(calendarsRow.waitForExistence(timeout: 10))
        calendarsRow.tap()

        XCTAssertTrue(app.staticTexts["Fixture Work"].waitForExistence(timeout: 10))
        let toggle = app.switches["Fixture Work"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.value as? String, "1")

        // Prove the toggle actually wires into the agenda, not just its own list.
        // The row's accessibility frame spans the whole list row, but only the switch
        // glyph itself is hittable (same as the stock iOS Settings toggle rows), so
        // tap a point inside the switch rather than the element's reported center.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(waitForValue(toggle, "0", timeout: 10))
        app.buttons["Home"].tap()
        XCTAssertTrue(waitForDisappearance(app.staticTexts["Fixture Standup"], timeout: 10))
    }

    func testAddExpenseUpdatesSettlement() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Budget")

        let hero = app.descendants(matching: .any)["budgetHero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 10))
        XCTAssertEqual(hero.label, "All square")

        app.buttons["Add expense"].tap()
        let amount = app.textFields["expenseAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        amount.tap()
        amount.typeText("10")
        app.buttons["Alquiler"].firstMatch.tap()
        app.segmentedControls.buttons["Guille"].tap()
        app.buttons["Save"].tap()

        XCTAssertTrue(waitForLabel(hero, "Lu owes Guille 5 euros", timeout: 10))
    }

    func testAddExpenseButtonLivesInNavigationBar() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Budget")
        XCTAssertTrue(app.navigationBars.buttons["Add expense"].waitForExistence(timeout: 10))
    }

    func testOversizedExpenseShowsInlineErrorAndKeepsSheet() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["Menu"].waitForExistence(timeout: 15))
        openHubScreen(app, row: "Budget")
        let add = app.buttons["Add expense"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()

        let amount = app.textFields["expenseAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        amount.tap()
        amount.typeText("2000000")
        app.buttons["Alquiler"].firstMatch.tap()
        app.buttons["Save"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["expenseError"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["expenseAmount"].exists)
    }

    private func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval, orMissing: Bool = false) -> Bool {
        let predicate = orMissing
            ? NSPredicate(format: "exists == false OR value == %@ OR value == nil OR value == ''", value)
            : NSPredicate(format: "value == %@", value)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func openAgendaDay(_ app: XCUIApplication, daysFromToday offset: Int) {
        let day = Calendar.current.date(byAdding: .day, value: offset, to: .now)!
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let cell = app.buttons[String(format: "agendaDay-%04d-%02d-%02d", c.year!, c.month!, c.day!)]
        if !cell.waitForExistence(timeout: 5) {
            // The strip may currently show a non-current week (e.g. a prior call already
            // selected a day in a later week); re-anchor on today before walking forward
            // so a fixed, bounded number of "Next week" taps always reaches the target.
            let today = app.buttons["Today"]
            if today.exists { today.tap() }
        }
        var attempts = 0
        while !cell.waitForExistence(timeout: 5), attempts < 2 {
            app.buttons["Next week"].tap()
            attempts += 1
        }
        XCTAssertTrue(cell.waitForExistence(timeout: 10))
        cell.tap()
    }
}
#endif
