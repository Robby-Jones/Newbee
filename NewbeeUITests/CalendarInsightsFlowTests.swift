import XCTest

/// History (list and calendar) and Insights pick up a feed logged on Home (docs/UX_SPEC.md §3.5, §3.6, §3.8).
final class CalendarInsightsFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLoggedBottleShowsInCalendarAndInsights() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLocale", "en_GB"]
        app.launch()

        let logBottle = app.buttons["logBottleButton"].firstMatch
        XCTAssertTrue(logBottle.waitForExistence(timeout: 10))
        logBottle.tap()
        let preset = app.buttons["bottle.preset.120"].firstMatch
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.tap()
        app.buttons["bottle.save"].firstMatch.tap()
        // Wait for the sheet to close and the save to land before leaving Home.
        let saved = NSPredicate(format: "label CONTAINS %@", "120 mL")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: saved, object: logBottle)], timeout: 5), .completed, logBottle.label)

        // History's List shows the bottle, and so does today's hour grid in Calendar.
        let historyTab = app.tabBars.buttons["History"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 5), "History tab missing")
        historyTab.tap()
        XCTAssertTrue(app.segmentedControls["history.mode"].waitForExistence(timeout: 5), "History didn't open: \(hierarchy(app))")
        XCTAssertTrue(element(in: app, containing: "Bottle · 120 mL").waitForExistence(timeout: 5), "List has no bottle row")
        let calendarMode = app.segmentedControls.buttons["Calendar"].firstMatch
        XCTAssertTrue(calendarMode.waitForExistence(timeout: 5), "Calendar mode missing")
        calendarMode.tap()
        // Week opens with today highlighted; tapping today opens it in the Day tab.
        let today = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", ", today")).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5), "Week has no today button: \(hierarchy(app))")
        today.tap()
        let dayScope = app.segmentedControls.buttons["Day"].firstMatch
        XCTAssertTrue(dayScope.waitForExistence(timeout: 5), "Scope picker missing")
        XCTAssertTrue(dayScope.isSelected, "Tapping a day didn't open the Day tab: \(hierarchy(app))")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "calendar.day.block", "Bottle · 120 mL")).firstMatch.waitForExistence(timeout: 5), "Day grid has no bottle block: \(hierarchy(app))")

        // Insights shows the bottle card and the one-day note.
        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["Feeds per day"].firstMatch.waitForExistence(timeout: 5), "No feeds card")
        XCTAssertTrue(app.staticTexts["Bottles"].firstMatch.waitForExistence(timeout: 5), "No bottles card: \(hierarchy(app))")
    }

    /// The accessibility tree on one line, so CI log formatters that keep only an error's first
    /// line still show it.
    @MainActor
    private func hierarchy(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " | ")
    }

    @MainActor
    private func element(in app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
