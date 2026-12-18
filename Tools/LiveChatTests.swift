import XCTest

// Opt-in smoke test. Copy into UITests before generation only for a live run.
@MainActor
final class LiveChatTests: XCTestCase {
    func testLiveAndReopen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["new"].tap()
        let input = app.descendants(matching: .any)["input"].firstMatch
        input.tap()
        input.typeText("Reply with exactly the word ORCHID")
        app.buttons["send"].tap()
        let answer = app.scrollViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "ORCHID")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 35))
        XCTAssertTrue(app.buttons["stop"].waitForNonExistence(timeout: 15))
        XCTAssertFalse(app.buttons["retry"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
    }
}
