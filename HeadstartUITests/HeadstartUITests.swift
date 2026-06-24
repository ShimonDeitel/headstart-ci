import XCTest

/// Smoke UI tests that launch the app and tab through the five screens.
final class HeadstartUITests: XCTestCase {

    override func setUp() { continueAfterFailure = false }

    private func launch(pro: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HEADSTART_NO_SK"] = "1"   // no StoreKit sign-in prompt
        app.launchEnvironment["HEADSTART_SEED"] = "1"    // seed a week so views have data
        if pro { app.launchEnvironment["HEADSTART_FORCE_PRO"] = "1" }
        app.launch()
        return app
    }

    func testLaunchesToThisWeek() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["This Week"].waitForExistence(timeout: 8))
    }

    func testTabsAllOpen() {
        let app = launch()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 8))
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Signals"].tap()
        XCTAssertTrue(app.navigationBars["Signals"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Patterns"].tap()
        XCTAssertTrue(app.navigationBars["Patterns"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        app.tabBars.buttons["This Week"].tap()
        XCTAssertTrue(app.navigationBars["This Week"].waitForExistence(timeout: 5))
    }

    func testProUnlocksPatterns() {
        let app = launch(pro: true)
        XCTAssertTrue(app.tabBars.buttons["Patterns"].waitForExistence(timeout: 8))
        app.tabBars.buttons["Patterns"].tap()
        XCTAssertTrue(app.navigationBars["Patterns"].waitForExistence(timeout: 5))
    }
}
