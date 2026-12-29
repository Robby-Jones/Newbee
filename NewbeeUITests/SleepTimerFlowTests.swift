import XCTest

/// Sleep path: Home → Start → Woke up → the nap in Recent, then undo.
final class SleepTimerFlowTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTimeASleepThenUndo() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLocale", "en_GB"]
        app.launch()

        let start = app.buttons["sleep.start"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()

        // The row turns into the running timer, and opens the sleep to move its start.
        let timer = app.buttons["sleep.timer"].firstMatch
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        timer.tap()
        XCTAssertTrue(app.switches["sleep.stillAsleep"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()

        let wake = app.buttons["sleep.wake"].firstMatch
        XCTAssertTrue(wake.waitForExistence(timeout: 5))
        wake.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        // Undo brings the timer back.
        let undo = app.buttons["sleep.undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(wake.waitForExistence(timeout: 5))
    }
}
