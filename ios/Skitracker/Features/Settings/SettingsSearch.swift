import Foundation

/// Alles, was die Suche in den Einstellungen findet. Einträge der Hauptseite erscheinen als echte Zeile
/// (Schalter direkt bedienbar), Einträge von Unterseiten als Link dorthin.
nonisolated enum SettingsItem: String, CaseIterable, Identifiable, Sendable {
    // Hauptseite
    case update, readiness, power, automation, ratingReminder, lockScreen, barometer, homeBase, homeReminder, navigationVoice, runVoice, demoFriend, backup, sunWeather, mapOnline
    case sensorLab, sensorsLive, recordingLog, replayCheck, detectionLab, replayDiagnostics, fusionCompare, testMode, coach, signature, version, whatsNew, sources
    // Unterseiten
    case maximumToday, profiles, powerAdvanced, customPlan, motionAnalysis, throttleInLift, autoPause, autoSave, rawStorage
    case autoStart, autoStop, fallHint, resumeAfterCrash, walkingTest, replaySource, recordRaw

    var id: String { rawValue }

    /// Unterseite, auf der ein Eintrag steht (nil = Hauptseite).
    enum Page: Sendable { case power, powerAdvanced, automation, testMode }

    var page: Page? {
        switch self {
        case .maximumToday, .profiles, .powerAdvanced: .power
        case .customPlan, .motionAnalysis, .throttleInLift, .autoPause, .autoSave, .rawStorage: .powerAdvanced
        case .autoStart, .autoStop, .fallHint, .resumeAfterCrash: .automation
        case .walkingTest, .replaySource, .recordRaw: .testMode
        default: nil
        }
    }

    var title: String {
        switch self {
        case .update: "Nach Update suchen"
        case .readiness: "Startklar?"
        case .power: "Genauigkeit & Akku"
        case .automation: "Automatik & Sicherheit"
        case .ratingReminder: "Nach Sternen fragen"
        case .lockScreen: "Tempo am Sperrbildschirm"
        case .barometer: "Barometer benutzen"
        case .homeBase: "Zuhause ist"
        case .homeReminder: "An den Heimweg erinnern"
        case .navigationVoice: "Navi spricht"
        case .runVoice: "Abfahrt im Lift ansagen"
        case .demoFriend: "Beispielfreund Alex"
        case .backup: "Skitage sichern"
        case .sunWeather: "Sonnige Pisten mit Wetter"
        case .mapOnline: "Weltkarte online"
        case .sensorLab: "Sensor-Labor"
        case .sensorsLive: "Sensoren live"
        case .recordingLog: "Protokoll der Aufzeichnung"
        case .replayCheck: "Auswertung prüfen"
        case .detectionLab: "Erkennung ausprobieren"
        case .replayDiagnostics: "Replay-Diagnose"
        case .fusionCompare: "Fusion A/B"
        case .testMode: "Testmodus"
        case .coach: "KI-Technikanalyse"
        case .signature: "Signatur gültig bis"
        case .version: "Version"
        case .whatsNew: "Was ist neu"
        case .sources: "Quellen und Lizenzen"
        case .maximumToday: "Maximal für heute"
        case .profiles: "Akku-Sparer, Ausgewogen, Technik, Maximal"
        case .powerAdvanced: "Erweitert"
        case .customPlan: "Benutzerdefiniert"
        case .motionAnalysis: "Technik-Analyse"
        case .throttleInLift: "GPS im Lift drosseln"
        case .autoPause: "Auto-Pause"
        case .autoSave: "Automatisch sparen"
        case .rawStorage: "Speicher und Rohdaten löschen"
        case .autoStart: "Auto-Start im Skigebiet"
        case .autoStop: "Auto-Stopp"
        case .fallHint: "Sturz-Hinweis"
        case .resumeAfterCrash: "Nach Abbruch weiter aufzeichnen"
        case .walkingTest: "Test beim Gehen"
        case .replaySource: "Datenquelle"
        case .recordRaw: "Rohdaten mitschreiben"
        }
    }

    /// Andere Wörter, unter denen man die Einstellung sucht.
    private var keywords: String {
        switch self {
        case .update: "aktualisieren neue version sidestore installieren"
        case .readiness: "prüfen vorbereitung berechtigung standort erlaubnis check bereit"
        case .power: "batterie strom verbrauch gps profil"
        case .automation: "automatisch start stopp sturz"
        case .ratingReminder: "bewerten bewertung piste mitteilung sperrbildschirm rating erinnerung"
        case .lockScreen: "live aktivität geschwindigkeit dynamic island"
        case .barometer: "höhe höhenmeter luftdruck gps sensor"
        case .homeBase: "ischgl samnaun hotel unterkunft heimweg"
        case .homeReminder: "mitteilung letzter lift nach hause"
        case .runVoice: "sprache stimme ton ansage kopfhörer vorlesen"
        case .navigationVoice: "sprache stimme ton ansage lautsprecher"
        case .demoFriend: "freunde crew test ausblenden deaktivieren ausschalten karte"
        case .backup: "backup export import einspielen kopie sicherung wiederherstellen gpx import andere app slopes ski tracks übernehmen"
        case .sunWeather: "wolken nebel bewölkung bewölkt sonne schatten vorhersage karte"
        case .mapOnline: "karte offline internet daten"
        case .sensorLab: "entwickler phyphox kurven csv gyroskop beschleunigung"
        case .sensorsLive: "entwickler rohwerte messwerte gps barometer"
        case .recordingLog: "entwickler log fehler absturz abbruch neustart lücke diagnose"
        case .detectionLab: "entwickler schwellwerte regler abfahrt lift falsch erkannt tuning"
        case .replayCheck: "entwickler selbsttest sollwerte replay erkennung vergleich"
        case .replayDiagnostics: "entwickler abspielen test"
        case .fusionCompare: "entwickler vergleich gyroskop"
        case .testMode: "entwickler gehen replay spaziergang"
        // Steht unter Heute → Tools, die Suche findet es trotzdem.
        case .coach: "video filmen gemini helium schwung lehrer fehler tipps"
        case .signature: "ablauf läuft ab sidestore erneuern 7 tage"
        case .version: "build nummer info"
        case .whatsNew: "neuerungen änderungen"
        case .sources: "openstreetmap wetter lawine impressum"
        case .maximumToday: "akku genau höchste"
        case .profiles: "profil akku batterie genauigkeit gps"
        case .powerAdvanced: "akku details plan"
        case .customPlan: "eigener plan profil hertz"
        case .motionAnalysis: "aufkantwinkel sprünge kurven gyroskop schwünge"
        case .throttleInLift: "akku sparen"
        case .autoPause: "stillstand hütte akku"
        case .autoSave: "wenig akku stromsparmodus"
        case .rawStorage: "speicherplatz replays aufräumen"
        case .autoStart: "automatisch starten standort"
        case .autoStop: "automatisch beenden"
        case .resumeAfterCrash: "absturz neustart standort immer beendet"
        case .fallHint: "unfall hilfe notfall crew freunde"
        case .walkingTest: "testmodus spaziergang zu fuß"
        case .replaySource: "replay testmodus sensoren abspielen"
        case .recordRaw: "replay testmodus sensoren aufzeichnen"
        }
    }

    /// Treffer in der Reihenfolge der Einstellungen, Treffer im Titel zuerst. Groß/klein und Umlaut-Punkte sind egal,
    /// bei mehreren Wörtern müssen alle vorkommen.
    static func matching(_ query: String) -> [SettingsItem] {
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let hits = allCases.filter { item in
            let text = fold(item.title + " " + item.keywords)
            return words.allSatisfy { text.contains($0) }
        }
        let inTitle = hits.filter { item in words.allSatisfy { fold(item.title).contains($0) } }
        return inTitle + hits.filter { !inTitle.contains($0) }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de"))
    }
}
