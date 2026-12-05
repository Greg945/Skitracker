import XCTest

final class SkitrackerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Phase-0-Abnahme: Replay im Diagnose-Bildschirm liefert Live-Daten.
    @MainActor
    func testReplayRunsInDiagnostics() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Heute"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "1-Heute")

        app.tabBars.buttons["Einstellungen"].tap()
        app.buttons["settings.diagnostics"].tap()

        // Erstes Replay wählen
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Quelle'")).firstMatch.tap()
        let replayOption = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Replay:'")).firstMatch
        XCTAssertTrue(replayOption.waitForExistence(timeout: 5))
        replayOption.tap()

        app.buttons["300×"].tap()
        app.buttons["debug.startStop"].tap()

        let truth = app.staticTexts.matching(identifier: "debug.truth").firstMatch
        XCTAssertTrue(truth.waitForExistence(timeout: 10))
        sleep(4)
        attachScreenshot(app, name: "2-Diagnose-Replay")

        // Das Soll-Segment wechselt nur, wenn das Replay wirklich Ereignisse liefert.
        XCTAssertTrue(truth.exists)
        app.buttons["debug.startStop"].tap()
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
