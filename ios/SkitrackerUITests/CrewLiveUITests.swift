import XCTest

/// Live-Crew mit dem eingebauten Beispiel-Server (`-crewSample`), ohne Netz.
final class CrewLiveUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testCrewSampleShowsFriendsAndInvite() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-crewSample"]
        app.launch()
        app.tabBars.buttons["Profil"].tap()
        app.buttons["Crew"].firstMatch.tap()
        let mia = app.descendants(matching: .any)["crewLive.friend.Mia"].firstMatch
        XCTAssertTrue(mia.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["vor 6 min"].waitForExistence(timeout: 5))
        attach(app, "L1-Crew-live")

        // Einladung mit QR-Code; danach ist Lena dabei
        app.buttons["crewLive.invite"].tap()
        let name = app.textFields["crewLive.name"]
        if name.waitForExistence(timeout: 5) {   // noch der Standardname „Ich“
            attach(app, "L2a-Name")
            name.tap()
            name.typeText("Test")
            app.buttons["crewLive.nameDone"].tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["crewLive.qr"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Lena ist dabei! Hier ist der Code für den Nächsten."].waitForExistence(timeout: 20))
        attach(app, "L2-Einladung")
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["crewLive.friend.Lena"].firstMatch.waitForExistence(timeout: 5))

        // Unsichtbar
        app.switches["crewLive.share"].firstMatch.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Du bist unsichtbar"].waitForExistence(timeout: 5))
        attach(app, "L3-Unsichtbar")

        // Freunde auf Karte und Pistenplan
        app.tabBars.buttons["Heute"].tap()
        sleep(4)
        attach(app, "L4-Karte")
        app.tabBars.buttons["Berg"].tap()
        sleep(3)
        attach(app, "L5-Berg")
    }

    /// Einladungslink: Nachfrage, bevor etwas geteilt wird.
    @MainActor
    func testInviteLinkAsksBeforeJoining() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-crewSample"]
        app.launch()
        let link = "skitracker://join#1.AQEBAQEBAQEBAQEBAQEBAQ.AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8.AwMDAwMDAwMDAwMDAwMDAw"
        app.open(URL(string: link)!)
        let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Öffnen"]
        if open.waitForExistence(timeout: 4) { open.tap() }
        XCTAssertTrue(app.buttons["crewLive.join"].waitForExistence(timeout: 10))
        attach(app, "L6-Beitreten")
        app.buttons["Nicht jetzt"].tap()
        XCTAssertFalse(app.buttons["crewLive.join"].waitForExistence(timeout: 2))
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
