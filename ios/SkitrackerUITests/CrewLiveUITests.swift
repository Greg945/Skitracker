import XCTest

/// Freunde mit dem eingebauten Beispiel-Server (`-crewSample`), ohne Netz.
final class CrewLiveUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testSampleShowsFriendsAndInvite() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-crewSample"]
        app.launch()
        app.tabBars.buttons["Profil"].tap()
        app.buttons["Freunde"].firstMatch.tap()
        let mia = app.descendants(matching: .any)["crewLive.friend.Mia"].firstMatch
        XCTAssertTrue(mia.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["vor 6 min"].waitForExistence(timeout: 5))
        attach(app, "L1-Freunde-live")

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
        XCTAssertTrue(app.staticTexts["Lena ist jetzt dein Freund! Hier ist der Code für den Nächsten."].waitForExistence(timeout: 20))
        attach(app, "L2-Einladung")
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["crewLive.friend.Lena"].firstMatch.waitForExistence(timeout: 5))

        // Unsichtbar
        openSharing(app)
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

    /// Freund antippen öffnet sein Profil; wer noch nichts schickt, bekommt eine Erklärung.
    @MainActor
    func testFriendProfile() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-crewSample"]
        app.launch()
        app.tabBars.buttons["Profil"].tap()
        app.buttons["Freunde"].firstMatch.tap()
        let mia = app.buttons["crew.profile.Mia"].firstMatch
        XCTAssertTrue(mia.waitForExistence(timeout: 15))
        attach(app, "F1-Freunde")
        mia.tap()
        XCTAssertTrue(app.descendants(matching: .any)["friend.stats"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["friend.today"].firstMatch.exists)
        XCTAssertTrue(app.buttons["friend.map"].exists)
        attach(app, "F2-Mia")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["crew.score"].firstMatch.waitForExistence(timeout: 5))
        attach(app, "F3-Mia-Vergleich")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let jonas = app.buttons["crew.profile.Jonas"].firstMatch
        XCTAssertTrue(jonas.waitForExistence(timeout: 5))
        jonas.tap()
        XCTAssertTrue(app.descendants(matching: .any)["friend.noStats"].firstMatch.waitForExistence(timeout: 5))
        attach(app, "F4-Jonas-ohne-Werte")
        // Freundschaft beenden führt zurück zur Liste
        let remove = app.buttons["friend.remove"].firstMatch
        for _ in 0..<4 where !(remove.exists && remove.isHittable) { app.swipeUp() }
        remove.tap()
        app.buttons["Entfernen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["crew.profile.Mia"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(jonas.exists)
        openSharing(app)
        XCTAssertTrue(app.switches["crewLive.shareStats"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["crewLive.sharePhoto"].firstMatch.exists)
    }

    /// Klappt „Was Freunde sehen“ auf.
    @MainActor
    private func openSharing(_ app: XCUIApplication) {
        let sharing = app.buttons["crewLive.sharing"].firstMatch
        for _ in 0..<4 where !(sharing.exists && sharing.isHittable) { app.swipeUp() }
        sharing.tap()
    }

    /// Bestenliste, Bewertungen der Freunde im Pistenblatt, selbst bewerten.
    @MainActor
    func testRatings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-crewSample"]
        app.launch()
        app.tabBars.buttons["Berg"].tap()
        app.buttons["Pisten & Lifte"].firstMatch.tap()
        let link = app.buttons["pistes.ratings"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        link.tap()
        let row = app.buttons["ratings.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        attach(app, "B1-Bewertungen")
        row.tap()
        let star = app.buttons["rating.star.4"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["map.detail"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Bewertungen"].firstMatch.tap()
        for _ in 0..<5 where !(star.exists && star.isHittable) { app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["rating.friend.Mia"].firstMatch.waitForExistence(timeout: 5))
        star.tap()
        XCTAssertTrue(app.buttons["rating.edit"].waitForExistence(timeout: 5))
        attach(app, "B2-Pistenblatt")
        app.buttons["rating.edit"].tap()
        XCTAssertTrue(app.buttons["editor.tag.view"].waitForExistence(timeout: 5))
        app.buttons["editor.tag.view"].tap()
        attach(app, "B3-Bearbeiten")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(app.staticTexts["Traumblick"].firstMatch.waitForExistence(timeout: 5))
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
        attach(app, "L6-Einladung")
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
