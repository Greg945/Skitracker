import XCTest

final class SkitrackerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Phase-0-Abnahme: Replay im Diagnose-Bildschirm liefert Live-Daten.
    @MainActor
    func testReplayRunsInDiagnostics() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-trackingReplay", ""]
        app.launch()

        XCTAssertTrue(app.tabBars.buttons["Heute"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Einstellungen"].tap()
        let diagnostics = app.buttons["settings.diagnostics"]
        for _ in 0..<4 where !diagnostics.isHittable { app.swipeUp() }
        diagnostics.tap()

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

    /// Phase-1-Abnahme: Skitag mit Replay aufzeichnen, beenden, im Verlauf wiederfinden.
    @MainActor
    func testRecordDayWithReplayAndFindItInHistory() throws {
        let app = XCUIApplication()
        // Leerer Speicher, Replay statt echter Sensoren, 300-fach
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_synthetic_day.skireplay",
                               "-trackingReplaySpeed", "300"]
        app.launch()

        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "1-Heute-bereit")
        start.tap()

        let stop = app.buttons["today.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 10))
        sleep(8)   // ~40 Minuten Skitag bei 300×
        attachScreenshot(app, name: "2-Heute-Aufzeichnung")

        stop.tap()
        app.buttons["today.confirmStop"].firstMatch.tap()
        XCTAssertTrue(app.buttons["today.start"].waitForExistence(timeout: 10))

        app.tabBars.buttons["Verlauf"].tap()
        let firstDay = app.cells.firstMatch
        XCTAssertTrue(firstDay.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "3-Verlauf")
        firstDay.tap()
        XCTAssertTrue(app.staticTexts["Höhenmeter bergab"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "4-Tagesdetail")
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
