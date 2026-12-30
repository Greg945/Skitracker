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

        openSettings(app)
        openDeveloper(app)
        let diagnostics = app.buttons["settings.diagnostics"]
        for _ in 0..<4 where !diagnostics.isHittable { app.swipeUp() }
        diagnostics.tap()

        // Synthetischen Skitag wählen (echte Rohdaten-Aufzeichnungen und die Fusions-Demo haben keine Soll-Abschnitte)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Quelle'")).firstMatch.tap()
        let replayOption = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Replay:' AND label CONTAINS 'synthetic'")).firstMatch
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
        finishDay(app)

        app.tabBars.buttons["Verlauf"].tap()
        let firstDay = firstDay(app)
        XCTAssertTrue(firstDay.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "3-Verlauf")
        firstDay.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "4-Tagesdetail")
    }

    /// Während der Aufnahme die bisherigen Fahrten ansehen (wie im Verlauf), ohne zu stoppen.
    @MainActor
    func testLiveRunsWhileRecording() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_synthetic_day.skireplay",
                               "-trackingReplaySpeed", "60"]
        app.launch()
        app.buttons["today.start"].tap()
        XCTAssertTrue(app.buttons["today.stop"].waitForExistence(timeout: 10))
        sleep(30)   // ~30 Minuten Skitag bei 60×: mindestens eine Abfahrt

        app.buttons["today.expand"].tap()
        let live = app.buttons["today.liveRuns"]
        let board = app.descendants(matching: .any)["today.board"].firstMatch
        for _ in 0..<3 where !live.isHittable { board.swipeUp() }
        attachScreenshot(app, name: "31-Heute-Fahrten-Karte")
        live.tap()
        let runCount = app.descendants(matching: .any)["live.runCount"].firstMatch
        XCTAssertTrue(runCount.waitForExistence(timeout: 20))
        attachScreenshot(app, name: "32-Bisherige-Fahrten")

        let firstRun = app.buttons["detail.run.1"]
        for _ in 0..<6 where !firstRun.isHittable { app.swipeUp() }
        firstRun.tap()
        XCTAssertTrue(app.navigationBars["Abfahrt 1"].waitForExistence(timeout: 5))
        let heatmap = app.descendants(matching: .any)["run.heatmap"].firstMatch
        XCTAssertTrue(heatmap.waitForExistence(timeout: 10))
        attachScreenshot(app, name: "33-Live-Abfahrt")
        heatmap.pinch(withScale: 2.5, velocity: 2)   // Karte in der Liste zoomen (zwei Finger)
        sleep(1)
        attachScreenshot(app, name: "33a-Heatmap-gezoomt")
        let bigMap = app.buttons["Große Karte"]       // ein Finger scrollt weiter die Liste
        for _ in 0..<6 where !bigMap.isHittable { app.swipeUp() }
        XCTAssertTrue(bigMap.isHittable)

        // Aufnahme läuft weiter
        let stop = app.buttons["today.stop"]
        for _ in 0..<3 where !stop.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "Aufnahme muss weiterlaufen")

        openSettings(app)
        let version = app.descendants(matching: .any)["settings.version"].firstMatch
        for _ in 0..<6 where !version.isHittable { app.swipeUp() }
        XCTAssertTrue(version.label.contains("Build"), version.label)
        attachScreenshot(app, name: "34-Version")
    }

    /// Ganzer Replay-Tag sofort abgespielt: Abfahrten und Liftfahrten erscheinen im Tagesdetail.
    func testFullDayShowsRunsAndLifts() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_synthetic_day.skireplay",
                               "-trackingReplaySpeed", "0"]
        app.launch()

        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        finishDay(app)   // Das Replay endet von selbst, danach ist der Tag gespeichert.

        app.tabBars.buttons["Verlauf"].tap()
        let firstDay = firstDay(app)
        XCTAssertTrue(firstDay.waitForExistence(timeout: 5))
        firstDay.tap()

        let runCount = app.descendants(matching: .any)["detail.runCount"]
        XCTAssertTrue(runCount.waitForExistence(timeout: 10))
        XCTAssertTrue(runCount.label.contains("5"), "Abfahrten: \(runCount.label)")
        attachScreenshot(app, name: "5-Tagesablauf")

        let firstRun = runInDetail(app)
        attachScreenshot(app, name: "6-Abfahrten")
        firstRun.tap()
        XCTAssertTrue(app.navigationBars["Abfahrt 1"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "7-Abfahrt")
    }

    /// Fusion per Replay (FUSION_PLAN Phase 3): Demo-Abfahrt mit IMU im Profil „Technik“ aufzeichnen,
    /// am Tagesende rechnet die Fusion; die Abfahrt zeigt „GPS + Sensoren, geglättet“.
    func testFusionDemoReplay() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_fusion_demo.skireplay",
                               "-trackingReplaySpeed", "0",
                               "-powerProfile", "technique"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        finishDay(app)

        app.tabBars.buttons["Verlauf"].tap()
        let day = firstDay(app)
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        day.tap()
        runInDetail(app).tap()
        XCTAssertTrue(app.navigationBars["Abfahrt 1"].waitForExistence(timeout: 5))
        let status = app.descendants(matching: .any)["fusion.status"].firstMatch
        unfold(app, "fusion.fold")
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        // Die Fusion läuft nach dem Ende im Hintergrund; die Ansicht lädt neu, sobald sie fertig ist.
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'GPS + Sensoren'"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 60), .completed,
                       "Nicht fusioniert: \(status.label), \(heat) (ab Stufe 2 rechnet die App absichtlich nicht)")
        attachScreenshot(app, name: "F1-Fusion-Abfahrt")
        // Schwünge (Phase 4) und Einfärbung nach Kurvenlage
        let count = app.descendants(matching: .any)["turns.count"].firstMatch
        unfold(app, "turns.fold")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertTrue(count.label.contains("5"), "Schwünge: \(count.label)")
        attachScreenshot(app, name: "F2-Schwuenge")
        let lean = app.buttons["Kurvenlage"].firstMatch
        for _ in 0..<8 where !(lean.exists && lean.isHittable) { app.swipeDown() }
        sleep(2)   // Karte fertig zeichnen lassen
        attachScreenshot(app, name: "F3-Karte-Tempo")
        lean.tap()
        let legend = app.descendants(matching: .any)["Farbskala Kurvenlage von 0 bis 60 Grad"].firstMatch
        XCTAssertTrue(legend.waitForExistence(timeout: 5), "Legende der Kurvenlage fehlt")
        sleep(2)
        attachScreenshot(app, name: "F4-Karte-Kurvenlage")

        // Entwickler → Fusion A/B: dieselbe Abfahrt mit Apple-Lage und Gyroskop rechnen
        openSettings(app)
        openDeveloper(app)
        let compare = app.buttons["settings.fusionCompare"].firstMatch
        for _ in 0..<8 where !compare.isHittable { app.swipeUp() }
        compare.tap()
        // Im UI-Test liegen die Rohdaten nur im Speicher, nicht als Datei: dann zeigt die Seite den Hinweis.
        XCTAssertTrue(app.navigationBars["Fusion A/B"].waitForExistence(timeout: 5))
        let run = app.buttons["fusionCompare.run.0"].firstMatch
        let empty = app.staticTexts["fusionCompare.empty"].firstMatch
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: run.exists ? run : empty)
        waitForExpectations(timeout: 10)
        attachScreenshot(app, name: "F5-Fusion-AB")
        if run.exists {
            run.tap()
            let result = app.descendants(matching: .any)["fusionCompare.result"].firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 90))
            attachScreenshot(app, name: "F6-Fusion-AB-Abfahrt")
        }
    }

    /// Piste bzw. Lift auf der Karte antippen: Detailblatt mit „Schon gefahren“, Zahlen und Fahrten.
    func testMapElementDetailShowsStats() throws {
        for (key, name) in [("piste:11", "29-Piste-Details"), ("lift:B3", "30-Lift-Details")] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "YES",
                                   "-trackingReplay", "ischgl_real_day.skireplay",
                                   "-trackingReplaySpeed", "0",
                                   "-mapSelect", key]
            app.launch()
            let start = app.buttons["today.start"]
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            start.tap()

            // Das Blatt öffnet sich auf „Heute“, sobald der Tag gespeichert ist.
            let count = app.descendants(matching: .any)["map.detail.count"].firstMatch
            XCTAssertTrue(count.waitForExistence(timeout: 30), "\(key), \(heat)")
            XCTAssertTrue(count.label.contains("2"), "\(key): \(count.label)")
            app.swipeUp()   // Blatt auf volle Höhe
            sleep(1)
            attachScreenshot(app, name: name)
            // Die Video-Karte schiebt die Daten der Piste nach unten.
            let length = app.descendants(matching: .any)["map.detail.length"].firstMatch
            for _ in 0..<3 where !length.waitForExistence(timeout: 2) { app.swipeUp() }
            XCTAssertTrue(length.exists, key)
            let rides = app.buttons["Deine Fahrten"].firstMatch
            for _ in 0..<4 where !rides.isHittable { app.swipeDown() }
            rides.tap()
            sleep(1)
            attachScreenshot(app, name: name + "-Fahrten")
            XCTAssertTrue(app.descendants(matching: .any)["map.detail.rides"].firstMatch.exists
                          || app.cells.count > 3, key)
            app.terminate()
        }
    }

    /// Video der Piste: Karte im Detailblatt, Player startet nach dem Antippen (braucht Netz).
    func testPisteVideoPlays() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "0",
                               "-mapSelect", "piste:7"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let play = app.buttons["map.detail.video.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 40))
        app.swipeUp()   // Blatt auf volle Höhe
        sleep(1)
        attachScreenshot(app, name: "31-Piste-Video")
        play.tap()
        // „Nochmal“ gibt es erst, wenn das Video wirklich läuft.
        let replay = app.buttons["map.detail.video.replay"].firstMatch
        XCTAssertTrue(replay.waitForExistence(timeout: 25))
        sleep(3)
        attachScreenshot(app, name: "32-Piste-Video-laeuft")
        replay.tap()
        XCTAssertTrue(app.buttons["map.detail.video.youtube"].firstMatch.exists)
    }

    /// Zeitregler: Uhrzeit schieben, Karte und Pistenplan zeigen die Sonne dazu, „Jetzt“ schließt ihn.
    func testSunTimeSlider() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-sunTime", "2026-12-22T11:00:00+01:00"]
        app.launch()
        let chip = app.buttons["map.sunChip"]
        XCTAssertTrue(chip.waitForExistence(timeout: 20))
        let before = chip.label
        chip.tap()
        let slider = app.sliders["sun.slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertTrue(chip.label.contains("11:00"), chip.label)
        slider.adjust(toNormalizedSliderPosition: 0.7)
        sleep(3)
        XCTAssertTrue(chip.label.contains("Uhr") && !chip.label.contains("11:00"), chip.label)
        attachScreenshot(app, name: "S5-Zeitregler-Karte")

        app.buttons["Pistenplan"].firstMatch.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        slider.adjust(toNormalizedSliderPosition: 0.15)
        sleep(2)
        attachScreenshot(app, name: "S6-Zeitregler-Plan")
        app.buttons["sun.now"].tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertEqual(chip.label, before)
    }

    /// Sonne auf Karte und Pistenplan, Sonnenzeiten nach dem Antippen einer Pistennummer.
    func testSunOnMapAndPlan() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-sunTime", "2026-12-22T11:00:00+01:00"]
        app.launch()
        let chip = app.descendants(matching: .any)["map.sunChip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 20))
        XCTAssertTrue(chip.label.contains("sonnig"), chip.label)
        sleep(4)   // Kacheln rendern
        attachScreenshot(app, name: "S1-Karte-Sonne")
        toggleSun(app)
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5))
        toggleSun(app)
        XCTAssertTrue(chip.waitForExistence(timeout: 5))

        app.buttons["Pistenplan"].firstMatch.tap()
        let plan = app.descendants(matching: .any)["map.plan"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(app, name: "S2-Plan-Sonne")
        // Der Plan ist auf ganze Höhe eingepasst und waagrecht zentriert: Bildpunkt → Bildschirm.
        let frame = plan.frame
        let zoom = frame.height / 3681
        plan.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.width / 2 + (2369 - 2500) * zoom, dy: 1859 * zoom)).tap()   // Nummer 11
        let sun = app.descendants(matching: .any)["map.detail.sun"].firstMatch
        XCTAssertTrue(sun.waitForExistence(timeout: 10))
        XCTAssertTrue(sun.label.contains("Sonnig"), sun.label)
        XCTAssertTrue(app.navigationBars["Piste 11"].exists)
        attachScreenshot(app, name: "S3-Piste-Sonnenzeit")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["map.detail.sunStatus"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "S4-Sonne-heute")
    }

    /// Offline-Karte mit Pisten, Liften und dem Track eines Tages auf echten Ischgler Pisten.
    /// Weltkarte mit eigenem Standort, Standort und Blickrichtung im Pistenplan, Testmodus Gehen.
    func testWorldMapLocationAndPlanMarker() throws {
        let app = XCUIApplication()
        // Fester Standort auf der Idalp, Blick nach Südosten (Richtung Greitspitze).
        app.launchArguments = ["-uiTesting", "YES", "-planLocation", "46.9800,10.3215,140", "-mapZoom", "3.5"]
        addUIInterruptionMonitor(withDescription: "Standort") { alert in
            for label in ["Beim Verwenden der App erlauben", "Allow While Using App", "Einmal erlauben", "Allow Once"]
            where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        app.launch()

        XCTAssertTrue(app.buttons["map.menu"].waitForExistence(timeout: 10))
        sleep(5)   // Kacheln rendern (Start mit `-mapZoom 3.5`: Europa)
        attachScreenshot(app, name: "W2-Weltkarte")
        openMapMenu(app)
        app.buttons["map.locate"].tap()
        sleep(5)
        attachScreenshot(app, name: "W1-Karte-Standort")

        app.tabBars.buttons["Berg"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["mountain.screen"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "W2a-Berg")
        app.buttons["mountain.plan"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["map.plan"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["plan.marker"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "W3-Pistenplan-Standort")
        openMapMenu(app)
        app.buttons["plan.locate"].tap()
        sleep(2)
        attachScreenshot(app, name: "W4-Pistenplan-gezoomt")

        openSettings(app)
        openDeveloper(app)
        let testMode = app.buttons["settings.testMode"]
        for _ in 0..<5 where !testMode.isHittable { app.swipeUp() }
        testMode.tap()
        let walking = app.switches["settings.walkingTest"]
        XCTAssertTrue(walking.waitForExistence(timeout: 5))
        let toggle = walking.switches.firstMatch.exists ? walking.switches.firstMatch : walking
        toggle.tap()
        closeSettings(app)
        app.tabBars.buttons["Heute"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["today.walkingTest"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "W5-Heute-Gehen")
        // Wieder aus (im UI-Test wird der Schalter nicht gespeichert, das Gerät behält seine Einstellung).
        openSettings(app)
        for _ in 0..<5 where !testMode.isHittable { app.swipeUp() }
        testMode.tap()
        XCTAssertTrue(walking.waitForExistence(timeout: 5))
        (walking.switches.firstMatch.exists ? walking.switches.firstMatch : walking).tap()
    }

    /// Technik-Demo (Replay mit Gyroskop-Werten): Aufkantwinkel, Kurven und Sprünge im Abfahrtsdetail.
    func testTechniqueDemoShowsLeanAndJumps() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_technique_demo.skireplay",
                               "-trackingReplaySpeed", "0"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        finishDay(app)

        app.tabBars.buttons["Verlauf"].tap()
        firstDay(app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        runInDetail(app).tap()
        let lean = app.descendants(matching: .any)["motion.maxLean"].firstMatch
        unfold(app, "motion.fold")
        XCTAssertTrue(lean.waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(app, name: "T1-Winkel-und-Kurven")
        let jumps = app.descendants(matching: .any)["motion.jumps"].firstMatch
        for _ in 0..<3 where !jumps.isHittable { app.swipeUp() }
        sleep(1)
        attachScreenshot(app, name: "T2-Spruenge")

        // Sprung auf der Heatmap-Karte (oben in der Abfahrt)
        for _ in 0..<12 { app.swipeDown() }
        XCTAssertTrue(app.descendants(matching: .any)["run.heatmap"].firstMatch.waitForExistence(timeout: 5))
        sleep(3)
        attachScreenshot(app, name: "T3-Heatmap-Sprung")

        // Schalter unter „Genauigkeit & Akku → Erweitert“
        openSettings(app)
        app.buttons["settings.power"].tap()
        app.buttons["settings.powerAdvanced"].tap()
        let toggle = app.switches["settings.motionAnalysis"]
        for _ in 0..<5 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "T4-Einstellungen-Technik")
        closeSettings(app)

        // Tag löschen: Wischen → Löschen → Bestätigen
        app.tabBars.buttons["Verlauf"].tap()
        let list = app.descendants(matching: .any)["history.list"]
        for _ in 0..<3 where !list.exists {   // Tag → Abfahrt: zweimal zurück zur Liste
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
        let cell = firstDay(app)
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        cell.swipeLeft()
        let delete = app.buttons["history.delete"].exists ? app.buttons["history.delete"] : app.buttons["Löschen"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        delete.tap()
        attachScreenshot(app, name: "T5-Loeschen-Rueckfrage")
        app.buttons["history.confirmDelete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Noch keine Skitage"].waitForExistence(timeout: 5))
    }

    /// Technik live auf „Heute“ während einer Abfahrt im Demo-Replay.
    func testLiveTechniqueOnToday() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_technique_demo.skireplay",
                               "-trackingReplaySpeed", "40"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["today.stop"].waitForExistence(timeout: 10), "Aufzeichnung läuft nicht")
        app.buttons["today.expand"].tap()
        let card = app.descendants(matching: .any)["today.technique"].firstMatch
        // Die Karte erscheint erst mit den ersten Technik-Werten, also nach der Liftfahrt am Anfang.
        XCTAssertTrue(card.waitForExistence(timeout: 90))
        // Warten, bis eine Abfahrt läuft (Winkel wird angezeigt)
        let lean = app.descendants(matching: .any)["today.technique.lean"].firstMatch
        var inRun = false
        for i in 0..<90 {
            if lean.exists, lean.label != "–" { inRun = true; break }
            sleep(1)
        }
        if !inRun { attachScreenshot(app, name: "L0-ohne-Abfahrt") }
        XCTAssertTrue(inRun, "keine Abfahrt mit Winkel")
        let board = app.descendants(matching: .any)["today.board"].firstMatch
        for _ in 0..<2 where !card.isHittable { board.swipeUp() }
        attachScreenshot(app, name: "L1-Technik-live")
        // Live-Werte sind als Schätzung beschriftet (maßgeblich ist die fusionierte Abfahrt)
        let estimate = app.descendants(matching: .any)["today.technique.estimate"].firstMatch
        XCTAssertTrue(estimate.exists)
        XCTAssertTrue(estimate.label.hasPrefix("Schätzung (live)"), estimate.label)
        let flash = app.descendants(matching: .any)["today.technique.jumpFlash"].firstMatch
        if flash.waitForExistence(timeout: 60) { attachScreenshot(app, name: "L2-Sprung-live") }
        // Fertige Abfahrten stehen schon unterwegs auf ihrer Piste.
        let caption = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Fahrt' AND label CONTAINS 'Piste'")).firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 30), "Pisten der bisherigen Fahrten fehlen")
        attachScreenshot(app, name: "L3-Heutige-Fahrten")
        app.buttons["today.stop"].tap()
        app.buttons["today.confirmStop"].firstMatch.tap()
    }

    func testMapShowsResortAndTrack() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "0"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        finishDay(app)

        sleep(5)   // Kacheln rendern
        attachScreenshot(app, name: "8-Karte")
        XCTAssertTrue(app.descendants(matching: .any)["map.attribution"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["today.start"].exists)

        app.tabBars.buttons["Berg"].tap()
        let plan = app.buttons["mountain.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "8a-Berg")
        app.swipeUp()
        sleep(1)
        attachScreenshot(app, name: "8b-Berg-Pisten")
        app.swipeDown()
        plan.tap()
        XCTAssertTrue(app.descendants(matching: .any)["map.plan"].waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(app, name: "9-Pistenplan")

        // Pisten im Tagesdetail
        app.tabBars.buttons["Verlauf"].tap()
        firstDay(app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        detailPanel(app).swipeUp()
        attachScreenshot(app, name: "10-Tag-Uebersicht")
        let firstRun = runInDetail(app)
        attachScreenshot(app, name: "10a-Abfahrten-im-Tag")
        firstRun.tap()
        // Heatmap und Höhenprofil (Phase 4)
        XCTAssertTrue(app.descendants(matching: .any)["run.heatmap"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["speed.legend"].firstMatch.exists)
        attachScreenshot(app, name: "11-Abfahrt")
        app.swipeUp()
        let profile = app.descendants(matching: .any)["run.profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["profile.selection"].firstMatch.exists, "Tempo an der gewählten Stelle bleibt stehen")
        attachScreenshot(app, name: "12-Heatmap-Profil")
        app.swipeDown()
        sleep(1)
        attachScreenshot(app, name: "12a-Heatmap")
        let bigMap = app.buttons["Große Karte"]
        for _ in 0..<10 where !(bigMap.exists && bigMap.isHittable) { app.swipeUp() }
        bigMap.tap()
        sleep(2)
        attachScreenshot(app, name: "12b-Abfahrt-Karte")

        app.tabBars.buttons["Verlauf"].tap()
        for _ in 0..<3 where !app.descendants(matching: .any)["history.list"].firstMatch.exists {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }
        XCTAssertTrue(app.descendants(matching: .any)["stats.runs"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "13-Saison")
        app.buttons["Bestwerte"].firstMatch.tap()
        let records = app.descendants(matching: .any)["stats.record.topSpeed"].firstMatch
        for _ in 0..<4 where !records.isHittable { app.swipeUp() }
        XCTAssertTrue(records.exists)
        attachScreenshot(app, name: "14-Bestwerte")
        let cabinet = app.descendants(matching: .any)["badges.cabinet"].firstMatch
        for _ in 0..<8 where !cabinet.exists { app.swipeUp() }
        XCTAssertTrue(cabinet.exists)
        attachScreenshot(app, name: "16-Abzeichen")

        app.tabBars.buttons["Berg"].tap()
        app.buttons["Pisten & Lifte"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pistes.progress"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "15-Pisten-Fortschritt")
    }

    /// Sensor-Labor (wie phyphox): Liste, Live-Kurven eines Sensors, CSV-Export nach Pause,
    /// Experimente Hangneigung und Höhen-Vergleich. Im Simulator mit künstlichen Werten.
    @MainActor
    func testSensorLab() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES"]
        app.launch()
        openSettings(app)
        openDeveloper(app)
        let lab = app.buttons["settings.lab"]
        for _ in 0..<4 where !lab.isHittable { app.swipeUp() }
        lab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["lab.screen"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "40-Sensor-Labor")
        app.swipeUp()
        attachScreenshot(app, name: "40a-Sensor-Labor-Strategie")
        app.swipeDown()

        app.buttons["lab.sensor.acceleration"].tap()
        let value = app.staticTexts["lab.value.0"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        sleep(3)
        XCTAssertNotEqual(value.label, "–")
        attachScreenshot(app, name: "41-Beschleunigung")
        app.buttons["lab.toggle"].tap()
        XCTAssertTrue(app.buttons["lab.export"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["lab.experiment.incline"].tap()
        let degrees = app.staticTexts["incline.degrees"]
        XCTAssertTrue(degrees.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertTrue(degrees.label.hasSuffix("°"), degrees.label)
        attachScreenshot(app, name: "42-Hangneigung")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["lab.experiment.altitude"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["lab.value.1"].firstMatch.waitForExistence(timeout: 5))
        sleep(3)
        attachScreenshot(app, name: "43-Hoehen-Vergleich")
    }

    /// Akku-Profil wählen, Automatik-Schalter, Anzeige der Akku-Steuerung während der Aufzeichnung.
    func testPowerSettingsAndLiveState() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_synthetic_day.skireplay",
                               "-trackingReplaySpeed", "60"]
        app.launch()
        openSettings(app)
        let powerPage = app.buttons["settings.power"]
        XCTAssertTrue(powerPage.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "17a-Einstellungen-Gruppen")
        // Suche: Schalter der Hauptseite direkt, Unterseiten als Link
        let search = app.searchFields.firstMatch
        search.tap(); search.typeText("Barometer")
        XCTAssertTrue(app.switches["settings.usesBarometer"].waitForExistence(timeout: 5))
        XCTAssertFalse(powerPage.exists)
        attachScreenshot(app, name: "17c-Einstellungen-Suche")
        search.buttons.firstMatch.tap()   // Text löschen
        for label in ["Abbrechen", "Cancel", "Schließen", "Close"] where app.buttons[label].exists { app.buttons[label].firstMatch.tap(); break }
        powerPage.tap()
        let profile = app.buttons["settings.profile.batterySaver"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.profile.technique"].exists)
        XCTAssertTrue(app.buttons["settings.profile.precise"].exists)
        profile.tap()
        XCTAssertTrue(profile.isSelected)
        attachScreenshot(app, name: "17-Akku-Einstellungen")
        app.buttons["settings.powerAdvanced"].tap()
        XCTAssertTrue(app.buttons["settings.profile.custom"].waitForExistence(timeout: 5))
        let details = app.descendants(matching: .any)["settings.details"].firstMatch
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        if details.exists { details.tap() }
        attachScreenshot(app, name: "17b-Plan-Details")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settings.automation"].tap()
        let autoStop = app.switches["settings.autoStop"]
        XCTAssertTrue(autoStop.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "18-Automatik")
        app.navigationBars.buttons.firstMatch.tap()
        openDeveloper(app)
        let sensors = app.buttons["settings.sensors"]
        for _ in 0..<5 where !sensors.isHittable { app.swipeUp() }
        sensors.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sensors.events"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "18a-Sensoren-live")
        closeSettings(app)

        app.tabBars.buttons["Heute"].tap()
        app.buttons["today.start"].tap()
        let expand = app.buttons["today.expand"]
        XCTAssertTrue(expand.waitForExistence(timeout: 10))
        expand.tap()
        let power = app.descendants(matching: .any)["today.power"].firstMatch
        XCTAssertTrue(power.waitForExistence(timeout: 10))
        XCTAssertTrue(power.label.contains("Akku-Sparer"), power.label)
        attachScreenshot(app, name: "19-Heute-Akku")
        app.buttons["today.stop"].tap()
        app.buttons["today.confirmStop"].firstMatch.tap()
    }

    /// Phase 6: Teilen-Bild, Tag abspielen und Warnung vor Ablauf der Signatur.
    func testShareReplayAndSignatureWarning() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "0",
                               "-signatureDaysLeft", "1"]
        app.launch()
        let warning = app.descendants(matching: .any)["today.signatureWarning"].firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("morgen"), warning.label)
        attachScreenshot(app, name: "20-Signatur-Warnung")

        app.buttons["today.start"].tap()
        finishDay(app)

        app.tabBars.buttons["Verlauf"].tap()
        firstDay(app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        app.buttons["detail.share"].tap()
        XCTAssertTrue(app.images["share.preview"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["share.button"].firstMatch.exists)
        attachScreenshot(app, name: "21-Teilen")
        app.buttons["share.strava"].firstMatch.tap()
        XCTAssertTrue(app.buttons["strava.open"].firstMatch.waitForExistence(timeout: 10))
        attachScreenshot(app, name: "21b-Strava")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Fertig"].tap()

        let replay = app.buttons["detail.replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        replay.tap()
        let time = app.staticTexts["replay.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 10))
        let before = time.label
        app.buttons["replay.play"].tap()
        sleep(3)
        XCTAssertNotEqual(time.label, before)
        app.buttons["replay.play"].tap()
        attachScreenshot(app, name: "22-Tag-abspielen")
        app.sliders["replay.slider"].adjust(toNormalizedSliderPosition: 0.45)
        sleep(1)
        attachScreenshot(app, name: "23-Tag-abspielen-Mittag")

        app.navigationBars.buttons.firstMatch.tap()
        openSettings(app)
        let signature = app.descendants(matching: .any)["settings.signature"].firstMatch
        for _ in 0..<6 where !signature.isHittable { app.swipeUp() }
        XCTAssertTrue(signature.exists)
        attachScreenshot(app, name: "24-Signatur-Info")
    }

    /// Phase 7: Wetter, Sturz-Hinweis, Wartezeiten, Technik.
    func testWeatherFallWaitsAndTechnique() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "0",
                               "-weatherSample", "-simulateFall"]
        app.launch()
        let fall = app.descendants(matching: .any)["fall.sheet"].firstMatch
        XCTAssertTrue(fall.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "25-Sturz-Hinweis")
        app.buttons["fall.ok"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["today.weather"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Schneefall · Wind 0 km/h"].exists || app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Schneefall'")).firstMatch.exists)
        attachScreenshot(app, name: "26-Wetter")

        app.buttons["today.start"].tap()
        finishDay(app)

        app.tabBars.buttons["Berg"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["mountain.weather"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Pisten & Lifte"].firstMatch.tap()
        app.buttons["Lifte"].firstMatch.tap()
        let waits = app.buttons["stats.waits"]
        for _ in 0..<5 where !waits.isHittable { app.swipeUp() }
        waits.tap()
        XCTAssertTrue(app.descendants(matching: .any)["waits.chart"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "27-Wartezeiten")

        app.tabBars.buttons["Verlauf"].tap()
        firstDay(app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        runInDetail(app).tap()
        let style = app.descendants(matching: .any)["technique.style"].firstMatch
        unfold(app, "technique.fold")
        XCTAssertTrue(style.waitForExistence(timeout: 5))
        for _ in 0..<3 where !style.isHittable { app.swipeUp() }
        attachScreenshot(app, name: "28-Technik")
    }

    /// Version 3.0: neue Tabs (Verlauf, Profil mit Freunden), Tagesdetail mit Unter-Tabs, Navigation auf der Piste.
    func testNewTabsCrewAndNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "0"]
        app.launch()
        app.buttons["today.start"].tap()
        finishDay(app)
        attachScreenshot(app, name: "N1-Heute")

        // Tagesdetail: Unter-Tabs
        app.tabBars.buttons["Verlauf"].tap()
        attachScreenshot(app, name: "N2-Verlauf-Tage")
        firstDay(app).tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.runCount"].waitForExistence(timeout: 10))
        sleep(2)
        attachScreenshot(app, name: "N3-Tag-Uebersicht")
        detailPanel(app).swipeUp()
        attachScreenshot(app, name: "N3a-Tag-Kacheln")
        app.buttons["detail.tabs.1"].tap()
        let bar = app.buttons["runsChart.bar.2"]
        for _ in 0..<4 where !bar.isHittable { detailPanel(app).swipeUp() }
        if bar.isHittable {
            bar.tap()
            sleep(1)
            attachScreenshot(app, name: "N3b-Abfahrt-schwebt")
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["Bestwerte"].firstMatch.tap()
        sleep(2)
        attachScreenshot(app, name: "N7-Bestwerte")

        // Profil mit Freunden
        app.tabBars.buttons["Profil"].tap()
        sleep(1)
        attachScreenshot(app, name: "N10-Profil")
        app.buttons["Freunde"].firstMatch.tap()
        let alex = app.buttons["crew.rank.Alex"].firstMatch
        XCTAssertTrue(alex.waitForExistence(timeout: 10))
        for _ in 0..<3 where !alex.isHittable { app.swipeUp() }
        attachScreenshot(app, name: "N11-Freunde")
        alex.tap()
        XCTAssertTrue(app.descendants(matching: .any)["friend.stats"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "N12-Profil-Alex")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["crew.score"].firstMatch.waitForExistence(timeout: 5))
        attachScreenshot(app, name: "N12b-Kopf-an-Kopf")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Berg: Pisten-Fortschritt und Navigation
        app.tabBars.buttons["Berg"].tap()
        attachScreenshot(app, name: "N14-Berg")
        app.buttons["Pisten & Lifte"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pistes.progress"].firstMatch.waitForExistence(timeout: 10))
        attachScreenshot(app, name: "N15-Pisten")
        app.buttons["Navi"].firstMatch.tap()
        let goal = app.buttons["navigate.goal.lift:B4"]
        XCTAssertTrue(goal.waitForExistence(timeout: 10))
        goal.tap()
        XCTAssertTrue(app.descendants(matching: .any)["navigate.preview"].firstMatch.waitForExistence(timeout: 15))
        sleep(2)
        attachScreenshot(app, name: "N16-Route")
        let go = app.buttons["navigate.start"]
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        go.tap()
        XCTAssertTrue(app.descendants(matching: .any)["nav.banner"].firstMatch.waitForExistence(timeout: 10))
        sleep(3)
        attachScreenshot(app, name: "N17-Navigation-Heute")
        app.buttons["nav.stop"].tap()

        app.buttons["Pistenplan"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["map.plan"].firstMatch.waitForExistence(timeout: 10))
        sleep(4)
        attachScreenshot(app, name: "N18-Plan-mit-Freund")
    }

    /// Vollbild auf Karte und Pistenplan: nur das Bild und der Knopf zum Schließen, sonst nichts.
    func testFullScreenMapAndPlan() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES", "-sunTime", "2026-12-22T11:00:00+01:00"]
        app.launch()
        let start = app.buttons["today.start"], full = app.buttons["map.fullScreen"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        sleep(3)
        attachScreenshot(app, name: "V1-Karte-normal")
        openMapMenu(app)
        for id in ["map.locate", "map.huts", "map.toilets", "map.sun"] { XCTAssertTrue(app.buttons[id].isHittable, id) }
        XCTAssertEqual(app.buttons["map.huts"].value as? String, "an")
        app.buttons["map.huts"].tap()
        XCTAssertEqual(app.buttons["map.huts"].value as? String, "aus")
        app.buttons["map.huts"].tap()
        attachScreenshot(app, name: "V1b-Kartenmenue")
        let close = app.buttons["map.fullScreen.close"]
        func checkFullScreen(_ shot: String) {
            full.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            XCTAssertTrue(start.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.tabBars.buttons["Berg"].isHittable)
            for id in ["map.menu", "map.fullScreen", "open.settings", "today.mapMode", "map.sunChip"] {
                XCTAssertFalse(app.descendants(matching: .any)[id].firstMatch.exists, id)
            }
            sleep(2)
            attachScreenshot(app, name: shot)
            close.tap()
            XCTAssertTrue(start.waitForExistence(timeout: 5))
        }
        checkFullScreen("V2-Karte-Vollbild")
        app.buttons["Pistenplan"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["map.plan"].firstMatch.waitForExistence(timeout: 10))
        toggleSun(app)
        XCTAssertTrue(app.descendants(matching: .any)["map.sunChip"].firstMatch.waitForNonExistence(timeout: 5))
        toggleSun(app)
        openMapMenu(app)
        checkFullScreen("V3-Plan-Vollbild")
        XCTAssertTrue(app.tabBars.buttons["Berg"].waitForExistence(timeout: 5))
        attachScreenshot(app, name: "V4-Plan-normal")
    }

    /// Navi: Startort als Station, als Punkt auf der Karte und zurück zum eigenen Standort.
    func testNavigationStartPoint() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES"]
        app.launch()
        app.tabBars.buttons["Berg"].tap()
        app.buttons["Navi"].firstMatch.tap()
        let origin = app.buttons["navigate.origin"].firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 10))
        attachScreenshot(app, name: "O1-Navi")
        origin.tap()
        let station = app.buttons["start.lift:A2.top"].firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 10))
        attachScreenshot(app, name: "O2-Startort")
        station.tap()
        XCTAssertTrue(station.waitForNonExistence(timeout: 5))
        XCTAssertTrue(origin.label.contains("Bergstation A2"), origin.label)
        let goal = app.buttons["navigate.goal.lift:B4"]
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap()
        XCTAssertTrue(app.descendants(matching: .any)["navigate.preview"].firstMatch.waitForExistence(timeout: 15))
        sleep(2)
        attachScreenshot(app, name: "O3-Route-ab-A2")

        origin.tap()
        let map = app.buttons["start.map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 5))
        map.tap()
        XCTAssertTrue(app.staticTexts["start.picked"].waitForExistence(timeout: 10))
        sleep(4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let confirm = app.buttons["start.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(app, name: "O4-Punkt-auf-Karte")
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertTrue(origin.label.contains("Punkt bei"), origin.label)

        origin.tap()
        let here = app.buttons["start.here"].firstMatch
        XCTAssertTrue(here.waitForExistence(timeout: 5))
        here.tap()
        XCTAssertTrue(here.waitForNonExistence(timeout: 5))
        XCTAssertFalse(origin.label.contains("Punkt bei"), origin.label)
    }

    /// Sperrbildschirm: Die Live-Aktivität erscheint und ändert sich mit dem Tempo. Die Mitteilungszentrale ist
    /// dieselbe Ansicht wie der Sperrbildschirm. Kein Bild vom ganzen Bildschirm: Dort stehen private Mitteilungen.
    func testLockScreenShowsSpeed() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "YES",
                               "-trackingReplay", "ischgl_real_day.skireplay",
                               "-trackingReplaySpeed", "20"]
        app.launch()
        let start = app.buttons["today.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["today.stop"].waitForExistence(timeout: 10))
        sleep(8)

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.002))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.9)))
        let speed = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Geschwindigkeit' AND label CONTAINS 'Höchsttempo'")).firstMatch
        XCTAssertTrue(speed.waitForExistence(timeout: 15), "Live-Aktivität fehlt")
        let whole = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Geschwindigkeit' AND label CONTAINS 'Höchsttempo'"))
            .allElementsBoundByIndex.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height } ?? speed
        print("LOCKSCREEN frame \(whole.frame) in \(springboard.frame)")
        // Nur die Anzeige ausschneiden (Bildschirmfoto in Pixeln, Rahmen in Punkten)
        let full = XCUIScreen.main.screenshot().image
        // Der gemeldete Rahmen umfasst nur die erste Zeile; die Tafel reicht bis zum rechten Rand.
        let cut = CGRect(x: whole.frame.minX, y: whole.frame.minY, width: springboard.frame.width - 2 * whole.frame.minX, height: 108)
        let image = UIGraphicsImageRenderer(size: cut.size).image { _ in full.draw(at: CGPoint(x: -cut.minX, y: -cut.minY)) }
        let picture = XCTAttachment(image: image)
        picture.name = "LS-Sperrbildschirm"
        picture.lifetime = .keepAlways
        add(picture)

        var seen: [String] = []
        let begin = Date()
        while Date().timeIntervalSince(begin) < 40 {
            let label = speed.label
            if label != seen.last {
                seen.append(label)
                print("LOCKSCREEN \(Int(Date().timeIntervalSince(begin))) s: \(label)")
            }
            usleep(500_000)
        }
        XCTAssertGreaterThan(seen.count, 2, "Anzeige ändert sich nicht")

        app.activate()
        sleep(2)   // Die Mitteilungszentrale gleitet erst weg und schluckt so lange Tipps.
        app.buttons["today.stop"].tap()
        app.buttons["today.confirmStop"].firstMatch.tap()
        finishDay(app)
    }

    /// Wärme des iPhones für Fehlermeldungen: Nach langen Testreihen drosselt iOS, und die Fusion pausiert.
    private var heat: String { "Temperaturstufe \(ProcessInfo.processInfo.thermalState.rawValue) von 3" }

    /// Skitag ist zu Ende: Rückblick abwarten und schließen, danach steht „Heute“ wieder bereit.
    private func finishDay(_ app: XCUIApplication) {
        let done = app.buttons["finished.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 30), "Rückblick fehlt")
        for _ in 0..<3 where !done.isHittable { app.swipeUp() }
        done.tap()
        XCTAssertTrue(app.buttons["today.start"].waitForExistence(timeout: 10))
    }

    /// Zugeklappte Tafel suchen und öffnen.
    private func unfold(_ app: XCUIApplication, _ identifier: String) {
        let fold = app.buttons[identifier].firstMatch
        for _ in 0..<8 where !(fold.exists && fold.isHittable) { app.swipeUp() }
        fold.tap()
    }

    /// Sonne auf Karte und Pistenplan an- oder ausschalten.
    private func toggleSun(_ app: XCUIApplication) {
        openMapMenu(app)
        app.buttons["map.sun"].firstMatch.tap()
        app.buttons["map.menu"].tap()
        XCTAssertTrue(app.buttons["map.sun"].waitForNonExistence(timeout: 5))
    }

    /// Alle Kartenknöpfe liegen hinter dem Kartenmenü.
    private func openMapMenu(_ app: XCUIApplication) {
        let open = app.buttons["map.fullScreen"]
        if !open.exists { app.buttons["map.menu"].tap() }
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    /// Einstellungen über das Zahnrad öffnen (kein eigener Tab mehr).
    /// Sensoren, Testmodus und Diagnose liegen hinter „Entwickler“ ganz unten.
    private func openDeveloper(_ app: XCUIApplication) {
        let developer = app.buttons["settings.developer"]
        for _ in 0..<5 where !developer.isHittable { app.swipeUp() }
        developer.tap()
    }

    private func openSettings(_ app: XCUIApplication) {
        let gear = app.buttons["open.settings"].firstMatch
        // Aus Unterseiten (Tag, Pistenplan …) erst zurück, dort gibt es kein Zahnrad.
        for _ in 0..<4 where !gear.waitForExistence(timeout: 2) {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        gear.tap()
        XCTAssertTrue(app.buttons["settings.done"].waitForExistence(timeout: 5))
    }

    /// Von einer Unterseite zurück und das Einstellungen-Blatt schließen.
    private func closeSettings(_ app: XCUIApplication) {
        let done = app.buttons["settings.done"]
        // Das Blatt liegt zuoberst: Nur sein Zurück-Knopf ist antippbar, auch aus tieferen Unterseiten.
        let backs = app.navigationBars.buttons.matching(identifier: "BackButton")
        for _ in 0..<4 where !(done.exists && done.isHittable) {
            backs.allElementsBoundByIndex.last { $0.isHittable }?.tap()
            sleep(1)
        }
        done.tap()
    }

    /// Tagesdetail: Unter-Tab „Abfahrten“ öffnen und die erste Abfahrt sichtbar machen.
    @discardableResult
    private func runInDetail(_ app: XCUIApplication) -> XCUIElement {
        let tab = app.buttons["detail.tabs.1"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let firstRun = app.buttons["detail.run.1"]
        XCTAssertTrue(firstRun.waitForExistence(timeout: 10))
        for _ in 0..<6 where !firstRun.isHittable { detailPanel(app).swipeUp() }
        return firstRun
    }

    /// Das ziehbare Blatt im Tagesdetail (darin scrollen statt auf der Karte).
    private func detailPanel(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["detail.panel"].firstMatch
    }

    /// Erster Skitag in der Verlauf-Liste.
    private func firstDay(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "history.day").firstMatch
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
