import XCTest

@MainActor
final class ChatUITests: XCTestCase {
    private let app = XCUIApplication()

    private func start(dark: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = ["-UITestChat", "-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        if dark { app.launchArguments.append("-TestDark") }
        app.launch()
        XCTAssertTrue(app.buttons["history"].waitForExistence(timeout: 8))
    }

    private func send(_ prompt: String) {
        let input = app.descendants(matching: .any)["input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap()
        input.typeText(prompt)
        app.buttons["send"].tap()
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testStopAndNavigate() {
        start()
        capture("Welcome")
        app.buttons["history"].tap()
        XCTAssertTrue(app.staticTexts["Здесь будут ваши чаты"].waitForExistence(timeout: 3))
        app.buttons["Готово"].tap()
        app.buttons["Объясни простыми словами"].tap()
        XCTAssertTrue(app.buttons["send"].isEnabled)
        capture("Keyboard")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Думаю…"].waitForExistence(timeout: 2))
        app.buttons["stop"].tap()
        XCTAssertTrue(app.staticTexts["Ответ остановлен"].waitForExistence(timeout: 3))
        app.buttons["retry"].tap()
        let partial = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Проверим")).firstMatch
        XCTAssertTrue(partial.waitForExistence(timeout: 4))
        app.buttons["stop"].tap()
        XCTAssertTrue(partial.exists)
        XCTAssertTrue(app.staticTexts["Ответ остановлен"].exists)
        capture("Partial")
        app.buttons["new"].tap()
        send("Second")
        app.buttons["history"].tap()
        let previous = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Объясни")).firstMatch
        XCTAssertTrue(previous.waitForExistence(timeout: 3))
        capture("History")
        previous.tap()
        XCTAssertTrue(app.staticTexts["Ответ остановлен"].waitForExistence(timeout: 3))
        XCTAssertTrue(partial.exists)
        XCTAssertFalse(app.staticTexts["Second"].exists)
    }

    func testErrorsAndRetry() {
        start(dark: true)
        for (prompt, error) in [("offline", "Нет соединения. Проверьте интернет."),
                                ("limit", "Лимит Groq исчерпан. Повторите позже."),
                                ("interrupted", "Ответ прервался. Попробуйте ещё раз.")] {
            send(prompt)
            XCTAssertTrue(app.staticTexts[error].waitForExistence(timeout: 7))
            capture(prompt)
            app.buttons["retry"].tap()
            XCTAssertTrue(app.buttons["stop"].waitForNonExistence(timeout: 7))
            XCTAssertFalse(app.staticTexts[error].exists)
            XCTAssertEqual(app.scrollViews.staticTexts.matching(identifier: prompt).count, 1)
        }
    }

    func testLongText() {
        start(dark: true)
        send("long")
        XCTAssertTrue(app.buttons["stop"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["stop"].waitForNonExistence(timeout: 12))
        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "24. Проверим")).firstMatch
        XCTAssertTrue(answer.exists)
        capture("Long")
        app.scrollViews.firstMatch.swipeDown()
        capture("Scrolled")
    }
}
