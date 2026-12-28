import Foundation

/// Woher die Höhe eines Punkts stammt (KORREKTUR2 1.1).
nonisolated enum AltitudeSource: UInt8, Codable, Hashable, Sendable {
    /// Barometer-Verlauf plus langsam nachgezogener GPS-Versatz
    case barometer = 1
    /// geglättete GPS-Höhe (Barometer fehlt oder reagiert nicht)
    case gps = 2
}

/// Schwellwerte des `VerticalEstimator` (KORREKTUR2 1.1, 1.2). Teil von `TrackingTuning`.
/// DEVICE-VERIFY: Schwellen mit echten Skitagen prüfen (Anteil Barometer-Modus, k je Lift/Abfahrt).
nonisolated struct VerticalTuning: Codable, Hashable, Sendable {
    /// Prozessrauschen des GPS-Höhenfilters [h, vz]: m²/s und (m/s)²/s.
    var processNoiseHeight = 0.05
    var processNoiseClimb = 0.02
    /// GPS-Höhe nur mit dieser vertikalen Genauigkeit (m) oder besser.
    var maxVerticalAccuracy = 8.0
    /// Kommt die Höhe aus dem GPS, zählen auch Fixes bis zu dieser Genauigkeit (m), entsprechend schwächer gewichtet,
    /// wenn seit `poorFixDelay` s kein genauer kam. Sonst bliebe die Höhe stehen (Handy ohne Barometer).
    var maxPoorVerticalAccuracy = 40.0
    var poorFixDelay: TimeInterval = 10
    /// Angenommene Genauigkeit (m), wenn das Handy keine meldet.
    var unknownVerticalAccuracy = 15.0
    /// Messrauschen σ = max(vAcc, minGPSSigma) · gpsSigmaFactor.
    var minGPSSigma = 3.0
    var gpsSigmaFactor = 2.0.squareRoot()
    /// χ²-Schwelle für Ausreißer (4σ).
    var outlierChi2 = 16.0
    /// Nach so vielen abgelehnten GPS-Höhen in Folge setzt sich der Filter neu (Notausgang).
    var maxConsecutiveOutliers = 10
    /// Referenz der Prüfung: gleitender Median über so viele Fixes, aber nur aus höchstens `maxReferenceSpan` s
    /// (gedrosseltes GPS im Lift: sonst verzerrt der Median über Minuten den Knick an der Bergstation) und mit
    /// mindestens `minReferenceFixes` Fixes.
    var referenceFixes = 15
    var maxReferenceSpan: TimeInterval = 30
    var minReferenceFixes = 5
    /// Prüffenster (s) und dafür nötige Mindestdauer (s).
    var checkWindow: TimeInterval = 180
    var minCheckSpan: TimeInterval = 60
    /// Geprüft wird nur, wenn die Referenz im Fenster mindestens so weit (m) schwankt.
    var minReferenceSwing = 8.0
    /// Steigung k Barometer/GPS: darunter unplausibel; zurück zum Barometer nur zwischen den Grenzen.
    var implausibleSlope = 0.4
    var plausibleSlopeLow = 0.7
    var plausibleSlopeHigh = 1.4
    /// Über dieser Steigung ist das Barometer ebenfalls unplausibel (reagiert viel zu stark).
    var implausibleSlopeHigh = 2.5
    /// Restfehler-RMS (m) über das Fenster, darüber springt oder hängt das Barometer. Bei verrauschtem GPS
    /// gilt mindestens `residualNoiseFactor` × erwartetes Rauschen der Referenz (1,25 · vAcc / √15), sonst
    /// meldet schon das Rauschen des Medians einen Fehler.
    var maxResidualRMS = 4.0
    var residualNoiseFactor = 3.0
    /// Paare nur in Bewegung (m/s): Im Stand ändert sich die Höhe nicht, schwankt die GPS-Höhe dort um 8 m,
    /// ist das Rauschen (sonst „reagiert nicht“ in jeder Pause).
    var minCheckSpeed = 1.0
    /// Streuung der Referenz mindestens so viel × ihr erwartetes Rauschen: Sonst ist die Schwankung vor allem
    /// Rauschen und k wird zur 0 hin verdünnt (flacher Ziehweg sähe aus wie ein blockiertes Barometer).
    var minSignalToNoise = 1.5
    /// Ein Wechsel gilt erst, wenn das Urteil so lange (s) anhält (kein Flattern bei einem einzelnen Fenster).
    var confirmTime: TimeInterval = 20
    /// Nachträglich: kürzere unplausible Strecken (s) werden nicht ersetzt.
    var minImplausibleDuration: TimeInterval = 60
    /// Im Barometer-Modus folgt der Versatz der GPS-Höhe mit dieser Verstärkung je Sekunde (τ ≈ 5 min).
    var offsetGainPerSecond = 0.003
    /// Startversatz aus dem Median so vieler GPS-Fixes.
    var startFixes = 10
    /// Beim Wechsel auf GPS klingt der Unterschied mit dieser Zeitkonstante (s) ab, statt zu springen.
    var transitionTime: TimeInterval = 60
    /// Höhenmeter-Hysterese im GPS-Modus (m); im Barometer-Modus gilt `TrackingTuning.altitudeHysteresis`.
    var gpsHysteresis = 4.0
    /// Bei ungenauer GPS-Höhe wächst sie mit (m je m gemeldeter Genauigkeit), sonst zählt das Wandern der Höhe im Stehen.
    var gpsHysteresisPerAccuracy = 0.6

    /// Schwelle für Höhenmeter aus dem GPS bei dieser gemeldeten Genauigkeit, m.
    func gpsHysteresis(accuracy: Double?) -> Double { max(gpsHysteresis, gpsHysteresisPerAccuracy * max(0, accuracy ?? 0)) }
    /// Das Barometer hat in der letzten Aufnahme nicht reagiert: gleich mit der GPS-Höhe beginnen, statt den Ausfall
    /// jedes Mal neu zu suchen. Misst es wieder richtig, wechselt die laufende Prüfung zurück.
    var barometerSuspect = false
    /// Schalter „Barometer benutzen“: aus = Höhe nur aus dem GPS, wie auf einem Handy ohne Barometer.
    var usesBarometer = true

    /// So schnell (m/s) kann sich die Höhe höchstens ändern (steile Schussfahrt, Gondel ins Tal: unter 15). Springt sie von einem
    /// Wert zum nächsten weiter (plus Messfehler), ist es ein Messfehler und zählt keine Höhenmeter.
    var maxVerticalSpeed = 15.0
    /// Spielraum für Druckstöße am Barometer (Tunnel, Gondeltür), m, und Lücke (s), ab der ein Sprung nicht mehr zu beurteilen ist.
    var barometerJumpMargin = 10.0
    var maxBarometerJumpGap: TimeInterval = 10
    /// So lange (s) nach einem Sprung der GPS-Höhe setzt sie weder höchsten/tiefsten Punkt noch den Versatz des Barometers.
    var altitudeJumpDistrust: TimeInterval = 120

    /// Ob sich die GPS-Höhe zwischen zwei Werten schneller ändert, als es geht (mit ihren gemeldeten Genauigkeiten).
    func isJump(_ change: Double, duration: Double, accuracyBefore: Double, accuracyAfter: Double) -> Bool {
        abs(change) > allowedChange(duration: duration, accuracyBefore: accuracyBefore, accuracyAfter: accuracyAfter)
    }

    func allowedChange(duration: Double, accuracyBefore: Double, accuracyAfter: Double) -> Double {
        maxVerticalSpeed * max(0, duration) + 2 * (max(accuracyBefore, minGPSSigma) + max(accuracyAfter, minGPSSigma))
    }

    static let standard = VerticalTuning()

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var t = VerticalTuning()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        t.processNoiseHeight = value(.processNoiseHeight, t.processNoiseHeight)
        t.processNoiseClimb = value(.processNoiseClimb, t.processNoiseClimb)
        t.maxVerticalAccuracy = value(.maxVerticalAccuracy, t.maxVerticalAccuracy)
        t.maxPoorVerticalAccuracy = value(.maxPoorVerticalAccuracy, t.maxPoorVerticalAccuracy)
        t.poorFixDelay = value(.poorFixDelay, t.poorFixDelay)
        t.unknownVerticalAccuracy = value(.unknownVerticalAccuracy, t.unknownVerticalAccuracy)
        t.minGPSSigma = value(.minGPSSigma, t.minGPSSigma)
        t.gpsSigmaFactor = value(.gpsSigmaFactor, t.gpsSigmaFactor)
        t.outlierChi2 = value(.outlierChi2, t.outlierChi2)
        t.maxConsecutiveOutliers = value(.maxConsecutiveOutliers, t.maxConsecutiveOutliers)
        t.referenceFixes = value(.referenceFixes, t.referenceFixes)
        t.maxReferenceSpan = value(.maxReferenceSpan, t.maxReferenceSpan)
        t.minReferenceFixes = value(.minReferenceFixes, t.minReferenceFixes)
        t.checkWindow = value(.checkWindow, t.checkWindow)
        t.minCheckSpan = value(.minCheckSpan, t.minCheckSpan)
        t.minReferenceSwing = value(.minReferenceSwing, t.minReferenceSwing)
        t.implausibleSlope = value(.implausibleSlope, t.implausibleSlope)
        t.plausibleSlopeLow = value(.plausibleSlopeLow, t.plausibleSlopeLow)
        t.plausibleSlopeHigh = value(.plausibleSlopeHigh, t.plausibleSlopeHigh)
        t.implausibleSlopeHigh = value(.implausibleSlopeHigh, t.implausibleSlopeHigh)
        t.maxResidualRMS = value(.maxResidualRMS, t.maxResidualRMS)
        t.residualNoiseFactor = value(.residualNoiseFactor, t.residualNoiseFactor)
        t.minCheckSpeed = value(.minCheckSpeed, t.minCheckSpeed)
        t.minSignalToNoise = value(.minSignalToNoise, t.minSignalToNoise)
        t.confirmTime = value(.confirmTime, t.confirmTime)
        t.minImplausibleDuration = value(.minImplausibleDuration, t.minImplausibleDuration)
        t.offsetGainPerSecond = value(.offsetGainPerSecond, t.offsetGainPerSecond)
        t.startFixes = value(.startFixes, t.startFixes)
        t.transitionTime = value(.transitionTime, t.transitionTime)
        t.gpsHysteresis = value(.gpsHysteresis, t.gpsHysteresis)
        t.gpsHysteresisPerAccuracy = value(.gpsHysteresisPerAccuracy, t.gpsHysteresisPerAccuracy)
        t.barometerSuspect = value(.barometerSuspect, t.barometerSuspect)
        t.usesBarometer = value(.usesBarometer, t.usesBarometer)
        t.maxVerticalSpeed = value(.maxVerticalSpeed, t.maxVerticalSpeed)
        t.barometerJumpMargin = value(.barometerJumpMargin, t.barometerJumpMargin)
        t.maxBarometerJumpGap = value(.maxBarometerJumpGap, t.maxBarometerJumpGap)
        t.altitudeJumpDistrust = value(.altitudeJumpDistrust, t.altitudeJumpDistrust)
        self = t
    }

    /// Messrauschen (Varianz) einer GPS-Höhe.
    func gpsVariance(verticalAccuracy: Double) -> Double {
        let s = max(verticalAccuracy, minGPSSigma) * gpsSigmaFactor
        return s * s
    }

    func isReliable(verticalAccuracy: Double?) -> Bool {
        guard let v = verticalAccuracy else { return false }
        return v > 0 && v <= maxVerticalAccuracy
    }

    /// Genauigkeit einer GPS-Höhe, die ohne genauere Fixes noch brauchbar ist, sonst nil.
    func usableAccuracy(verticalAccuracy: Double?) -> Double? {
        let v = verticalAccuracy ?? unknownVerticalAccuracy
        return v > 0 && v <= maxPoorVerticalAccuracy ? v : nil
    }

    /// Ob ein Fix in die Prüfung eingeht (Tempo unbekannt zählt als Bewegung).
    func isMoving(speed: Double?) -> Bool { (speed ?? .infinity) >= minCheckSpeed }

    /// Erwartetes Rauschen (1σ) des Medians über `count` Fixes (Standard: `referenceFixes`) mit diesen
    /// Genauigkeiten, m.
    func referenceNoise(verticalAccuracies v: [Double], count: Int? = nil) -> Double {
        guard !v.isEmpty else { return 0 }
        let typical = VerticalEstimator.median(v.map { max($0, minGPSSigma) })
        return 1.25 * typical / Double(max(count ?? referenceFixes, 1)).squareRoot()
    }
}

/// Ergebnis einer Prüfung Barometer gegen GPS-Referenz über ein Fenster.
nonisolated struct BaroCheck: Codable, Hashable, Sendable {
    /// Steigung k (Barometer gegen Referenz, beide ohne Mittelwert); 1 = Barometer folgt dem GPS.
    var slope: Double
    /// Restfehler-RMS nach Abzug von k · Referenz, m.
    var residualRMS: Double
    /// Grenze für den Restfehler (aus dem Rauschen der Referenz), m.
    var residualLimit: Double = 4

    /// Kleinste Quadrate über Paare (Referenz, Barometer). nil, wenn die Referenz zu wenig schwankt
    /// oder das Fenster zu kurz ist.
    static func evaluate(times: [Double], reference: [Double], barometer: [Double], tuning: VerticalTuning,
                         referenceNoise: Double = 0) -> BaroCheck? {
        guard reference.count >= 3, reference.count == barometer.count, let t0 = times.first, let t1 = times.last,
              t1 - t0 >= tuning.minCheckSpan,
              let lo = reference.min(), let hi = reference.max(), hi - lo >= tuning.minReferenceSwing else { return nil }
        let n = Double(reference.count)
        let mr = reference.reduce(0, +) / n, mb = barometer.reduce(0, +) / n
        var srr = 0.0, srb = 0.0
        for i in reference.indices {
            srr += (reference[i] - mr) * (reference[i] - mr)
            srb += (reference[i] - mr) * (barometer[i] - mb)
        }
        guard srr > 0, (srr / n).squareRoot() >= tuning.minSignalToNoise * referenceNoise else { return nil }
        let k = srb / srr
        var ss = 0.0
        for i in reference.indices {
            let r = (barometer[i] - mb) - k * (reference[i] - mr)
            ss += r * r
        }
        return BaroCheck(slope: k, residualRMS: (ss / n).squareRoot(),
                         residualLimit: max(tuning.maxResidualRMS, tuning.residualNoiseFactor * referenceNoise))
    }

    /// Barometer unplausibel (Wechsel auf GPS)?
    /// Barometer unplausibel? `residualMargin`: Faktor auf die Restfehler-Grenze, wenn k selbst passt
    /// (die nachträgliche Prüfung ist strenger, damit verrauschtes GPS allein keinen gesunden Tag umschreibt).
    func isImplausible(_ t: VerticalTuning, residualMargin: Double = 1) -> Bool {
        if slope < t.implausibleSlope || slope > t.implausibleSlopeHigh { return true }
        let slopeFine = slope > t.plausibleSlopeLow && slope < t.plausibleSlopeHigh
        return residualRMS > residualLimit * (slopeFine ? residualMargin : 1)
    }

    /// Barometer wieder plausibel (Wechsel zurück)?
    func isPlausible(_ t: VerticalTuning) -> Bool {
        slope > t.plausibleSlopeLow && slope < t.plausibleSlopeHigh && residualRMS <= residualLimit
    }
}

/// Höhe für alle Nutzer (TrackingEngine, PowerPolicy, Fusion-Vorbereitung): Barometer für den Verlauf,
/// solange es zum GPS passt, sonst geglättete GPS-Höhe (KORREKTUR2 1.1).
///
/// Live und kausal; rein und als Ganzes speicherbar (Teil des Engine-Zustands).
/// - GPS-Höhenfilter (Kalman [h, vz]) mit χ²-Test, immer aktiv.
/// - Prüfung: gleitender Median von 15 GPS-Fixes gegen das Barometer zur Mittelzeit dieser Fixes (sonst
///   hinkt die Referenz bei GPS alle 2 s rund 15 s nach), Fenster 180 s, Steigung k mit Hysterese.
/// - Ausgabe: Barometer + Versatz (folgt langsam dem GPS) oder GPS; beim Wechsel stetig.
/// Apples absolute Höhe ist nur Startwert, solange kein GPS da ist.
nonisolated struct VerticalEstimator: Codable, Hashable, Sendable {
    struct Sample: Codable, Hashable, Sendable {
        var t: Double
        var h: Double
    }

    /// Paar für die Prüfung: Zeit, GPS-Referenz (Median), Barometer relativ zur selben Zeit.
    struct Pair: Codable, Hashable, Sendable {
        var t: Double
        var reference: Double
        var barometer: Double
        /// erwartetes Rauschen der Referenz, m
        var noise: Double?
    }

    struct Fix: Codable, Hashable, Sendable {
        var t: Double
        var h: Double
        var accuracy: Double
        var moving: Bool
    }

    // Modus und Prüfung
    private(set) var mode: AltitudeSource?
    private(set) var lastCheck: BaroCheck?
    /// Zählt Moduswechsel (Nutzer mit eigenem Fenster setzen es dann zurück).
    private(set) var modeChanges = 0
    private(set) var lastTime: Double?

    // GPS-Höhenfilter
    private var kfH: Double?
    private var kfV = 0.0
    private var p00 = 0.0, p01 = 0.0, p11 = 0.0
    private var kfTime: Double?
    private var outliers = 0
    /// Letzte (auch ungenaue) GPS-Höhe, falls der Filter noch nichts hat.
    private var lastRawGPS: Double?
    // Optional, damit ältere gespeicherte Zustände ohne diese Felder lesbar bleiben.
    /// Zeit des letzten genauen Fixes (`VerticalTuning.isReliable`).
    private var lastReliable: Double?
    /// Übernommene Höhen seit dem (Neu-)Start des Filters.
    private var acceptedFixes: Int?
    private var lastFixMoving: Bool?
    /// Letzter Wert für den GPS-Filter und ob die laufende Reihe von Ausreißern einen unmöglichen Sprung enthält.
    private var lastFix: Fix?
    private var outlierJump: Bool?
    /// Bis dahin ist die GPS-Höhe nach einem Sprung unsicher (`VerticalTuning.altitudeJumpDistrust`).
    private var distrustUntil: Double?
    /// Summe der herausgerechneten Barometer-Sprünge und Zeit des letzten Werts.
    private var barometerShift: Double?
    private var lastBarometer: Double?

    // Barometer
    private(set) var hasBarometer = false
    private var rel: Double?
    private var offset: Double?
    private var offsetFinal = false
    private var lastOffsetUpdate: Double?
    private var startFixes: [Double] = []
    private var absoluteStart: Double?

    // Prüfung
    private var recentFixes: [Fix] = []
    private var baroHistory: [Sample] = []
    private var pairs: [Pair] = []
    /// Seit wann das Urteil für einen Wechsel spricht
    private var pendingSince: Double?

    // weicher Übergang beim Wechsel auf GPS
    private var transitionOffset = 0.0
    private var transitionStart: Double?
    private var transitionTau = 60.0

    init() {}

    // MARK: Ausgabe

    /// Beste Höhe jetzt (m über Meer), nil ohne jede Höhenquelle.
    var altitude: Double? {
        switch mode {
        case .barometer?:
            if let rel, let offset { return rel + offset }
            return gpsHeight ?? absoluteStart
        case .gps?:
            return (gpsHeight ?? absoluteStart).map { $0 + currentTransition }
        case nil:
            return absoluteStart
        }
    }

    /// Ob der Startversatz feststeht bzw. der GPS-Filter eingeschwungen ist (vorher kann die Höhe noch springen).
    var isSettled: Bool {
        switch mode {
        case .barometer?: offsetFinal
        case .gps?: (acceptedFixes ?? 0) >= Self.settledFixes && !isDistrusted
        case nil: false
        }
    }

    private var isDistrusted: Bool { (lastTime ?? 0) < (distrustUntil ?? -.infinity) }

    /// Höhe für Steigraten (PowerPolicy): im Barometer-Modus das Barometer selbst (ohne Versatzsprünge),
    /// sonst die GPS-Höhe des Filters, auf `time` fortgeschrieben. Nur innerhalb eines Modus vergleichbar.
    func trendHeight(at time: Double) -> Double? {
        switch mode {
        case .barometer?: return rel
        case .gps?:
            guard let h = kfH, let t = kfTime else { return absoluteStart }
            return h + kfV * max(0, min(time - t, 30))
        case nil: return nil
        }
    }

    /// Urteil über das Barometer am Ende einer Aufnahme: true = folgt dem GPS, false = reagiert nicht,
    /// nil = nicht zu entscheiden (kein Barometer, zu wenig Höhenänderung oder nur gestört).
    func barometerWorks(tuning: VerticalTuning) -> Bool? {
        guard hasBarometer, let check = lastCheck else { return nil }
        switch mode {
        case .barometer?: return check.isPlausible(tuning) ? true : nil
        case .gps?: return check.slope < tuning.implausibleSlope ? false : nil
        case nil: return nil
        }
    }

    /// GPS-Höhe des Filters, nil vor der ersten brauchbaren Messung.
    var gpsHeight: Double? { kfH ?? lastRawGPS }

    /// Ob der letzte brauchbare Fix in Bewegung war (ohne Fix: ja). Im Stand wandert die GPS-Höhe um mehrere Meter.
    var isMoving: Bool { lastFixMoving ?? recentFixes.last?.moving ?? true }

    /// Steigrate des GPS-Filters, m/s.
    var gpsClimbRate: Double? { kfH == nil ? nil : kfV }

    private var currentTransition: Double {
        guard let start = transitionStart, let now = lastTime, transitionOffset != 0 else { return 0 }
        return transitionOffset * exp(-max(0, now - start) / max(transitionTau, 1))
    }

    // MARK: Eingaben

    mutating func addBarometer(_ raw: Double, at date: Date, tuning: VerticalTuning) {
        let t = date.timeIntervalSinceReferenceDate
        tick(t)
        guard tuning.usesBarometer else { return dropBarometer(at: t, tuning: tuning) }
        let relative = withoutJump(raw, at: t, tuning: tuning)
        if !hasBarometer {
            hasBarometer = true
            // Erstes Barometer: Modus Barometer (Startzustand plausibel, außer es fiel zuletzt aus). Versatz so, dass es stetig weitergeht;
            // der Startversatz kommt danach aus dem Median der nächsten GPS-Fixes.
            if let h = altitude { offset = h - relative }
            startFixes = []
            offsetFinal = false
            setMode(tuning.barometerSuspect ? .gps : .barometer, at: t, from: nil, tuning: tuning)
        }
        rel = relative
        if offset == nil, let h = gpsHeight ?? absoluteStart { offset = h - relative }
        baroHistory.append(Sample(t: t, h: relative))
        let keep = tuning.checkWindow + 240
        if let first = baroHistory.first, t - first.t > keep + 30 {
            baroHistory.removeAll { t - $0.t > keep }
        }
    }

    /// Rechnet unmögliche Sprünge des Barometers heraus; danach geht es auf der alten Höhe weiter.
    private mutating func withoutJump(_ raw: Double, at t: Double, tuning: VerticalTuning) -> Double {
        let shift = barometerShift ?? 0
        let dt = t - (lastBarometer ?? -.infinity)
        lastBarometer = t
        if let last = rel, dt >= 0, dt <= tuning.maxBarometerJumpGap,
           abs(raw + shift - last) > tuning.maxVerticalSpeed * dt + tuning.barometerJumpMargin {
            barometerShift = last - raw
        }
        return raw + (barometerShift ?? 0)
    }

    mutating func addAbsolute(altitude: Double, accuracy: Double, at date: Date, maxAccuracy: Double) {
        guard accuracy >= 0, accuracy <= maxAccuracy, altitude.isFinite else { return }
        tick(date.timeIntervalSinceReferenceDate)
        // Nur Startwert, solange kein GPS da ist: beruht auf demselben Barometer und springt beim Neukalibrieren.
        guard kfH == nil else { return }
        absoluteStart = altitude
        if mode == nil { mode = hasBarometer ? .barometer : nil }
        if hasBarometer, !offsetFinal, let rel { offset = altitude - rel }
    }

    mutating func addGPS(altitude: Double?, verticalAccuracy: Double?, speed: Double? = nil, at date: Date,
                         tuning: VerticalTuning) {
        guard let z = altitude, z.isFinite else { return }
        let t = date.timeIntervalSinceReferenceDate
        // Höhe vor diesem Fix: Daran schließt ein Moduswechsel an, sonst ginge das Rauschen des Fixes als Sprung ein
        let before = self.altitude
        tick(t)
        if !tuning.usesBarometer { dropBarometer(at: t, tuning: tuning) }
        if kfH == nil { lastRawGPS = z }
        if mode == nil { setMode(hasBarometer && !tuning.barometerSuspect ? .barometer : .gps, at: t, from: nil, tuning: tuning) }
        guard tuning.isReliable(verticalAccuracy: verticalAccuracy), let vAcc = verticalAccuracy else {
            return addPoorGPS(z, verticalAccuracy: verticalAccuracy, speed: speed, at: t, tuning: tuning)
        }
        lastReliable = t
        lastFixMoving = tuning.isMoving(speed: speed)
        let accepted = filterGPS(z, accuracy: vAcc, at: t, tuning: tuning)

        // Startversatz aus dem Median der ersten Fixes, nicht aus einem einzelnen
        if hasBarometer, !offsetFinal, let rel {
            startFixes.append(z - rel)
            offset = Self.median(startFixes)
            if startFixes.count >= tuning.startFixes { offsetFinal = true; lastOffsetUpdate = t }
        }

        // Versatz folgt langsam der GPS-Höhe (Drift, Wetter)
        if mode == .barometer, offsetFinal, let rel, let h = kfH, let current = offset, !isDistrusted {
            let dt = min(max(t - (lastOffsetUpdate ?? t), 0), 10)
            let gain = min(1, tuning.offsetGainPerSecond * max(dt, 1))
            offset = current + gain * ((h - rel) - current)
            lastOffsetUpdate = t
        }

        // Prüfung des Barometers
        guard accepted else { return }
        recentFixes.append(Fix(t: t, h: z, accuracy: vAcc, moving: tuning.isMoving(speed: speed)))
        if recentFixes.count > tuning.referenceFixes { recentFixes.removeFirst(recentFixes.count - tuning.referenceFixes) }
        guard hasBarometer else { return }
        let window = recentFixes.filter { t - $0.t <= tuning.maxReferenceSpan }
        guard window.count >= tuning.minReferenceFixes else { return }
        let center = window[window.count / 2]
        pairs.removeAll { center.t - $0.t > tuning.checkWindow }
        guard center.moving, let b = baroValue(at: center.t) else { return }
        pairs.append(Pair(t: center.t, reference: Self.median(window.map(\.h)), barometer: b,
                          noise: tuning.referenceNoise(verticalAccuracies: window.map(\.accuracy), count: window.count)))
        check(at: t, previous: before, tuning: tuning)
    }

    /// Die App wurde während der Aufnahme neu gestartet: Das Barometer zählt wieder ab 0. Bis zum ersten neuen Wert gilt
    /// die GPS-Höhe, dann schließt es dort an und der Versatz wird wie am Anfang neu bestimmt.
    mutating func restartBarometer() {
        guard hasBarometer else { return }
        forgetBarometer()
        if mode == .barometer { modeChanges += 1 }   // neuer Höhenverlauf für Höhenmeter und Steigrate
    }

    // MARK: Intern

    /// So viele übernommene Fixes, bis die GPS-Höhe als eingeschwungen gilt.
    static let settledFixes = 10

    /// Ungenauer Fix: hält im GPS-Modus die Höhe am Laufen, geht aber nicht in Versatz oder Prüfung des Barometers ein.
    private mutating func addPoorGPS(_ z: Double, verticalAccuracy: Double?, speed: Double?, at t: Double,
                                     tuning: VerticalTuning) {
        guard mode == .gps, let accuracy = tuning.usableAccuracy(verticalAccuracy: verticalAccuracy),
              t - (lastReliable ?? -.infinity) >= tuning.poorFixDelay else { return }
        _ = filterGPS(z, accuracy: accuracy, at: t, tuning: tuning)
        lastFixMoving = tuning.isMoving(speed: speed)
    }

    /// Barometer in den Einstellungen ausgeschaltet: ohne Sprung auf GPS-Höhe wechseln und alles vergessen,
    /// was vom Barometer kommt. Wird es wieder eingeschaltet, beginnt es wie beim ersten Wert.
    private mutating func dropBarometer(at t: Double, tuning: VerticalTuning) {
        guard hasBarometer else { return }
        if mode == .barometer { setMode(.gps, at: t, from: altitude, tuning: tuning) }
        hasBarometer = false
        forgetBarometer()
    }

    private mutating func forgetBarometer() {
        rel = nil
        barometerShift = nil
        lastBarometer = nil
        offset = nil
        offsetFinal = false
        lastOffsetUpdate = nil
        startFixes = []
        baroHistory = []
        pairs = []
        pendingSince = nil
        lastCheck = nil
    }

    private mutating func tick(_ t: Double) {
        lastTime = max(lastTime ?? t, t)
    }

    /// false: Der Wert ist ein Ausreißer und zählt nicht.
    private mutating func filterGPS(_ z: Double, accuracy: Double, at t: Double, tuning: VerticalTuning) -> Bool {
        let r = tuning.gpsVariance(verticalAccuracy: accuracy)
        let jumped = lastFix.map { tuning.isJump(z - $0.h, duration: t - $0.t, accuracyBefore: $0.accuracy, accuracyAfter: accuracy) } ?? false
        lastFix = Fix(t: t, h: z, accuracy: accuracy, moving: true)
        guard let h = kfH, let t0 = kfTime else {
            kfH = z; kfV = 0; p00 = r; p01 = 0; p11 = 1; kfTime = t; acceptedFixes = 1
            return true
        }
        // Vorhersage
        let dt = max(0, t - t0)
        let hp = h + kfV * dt
        let a00 = p00 + 2 * dt * p01 + dt * dt * p11 + tuning.processNoiseHeight * dt
        let a01 = p01 + dt * p11
        let a11 = p11 + tuning.processNoiseClimb * dt
        kfTime = t
        let y = z - hp, s = a00 + r
        if y * y / s > tuning.outlierChi2, outliers < tuning.maxConsecutiveOutliers {
            outlierJump = jumped || outliers > 0 && outlierJump == true
            outliers += 1
            kfH = hp; p00 = a00; p01 = a01; p11 = a11
            return false
        }
        if outliers >= tuning.maxConsecutiveOutliers {
            // GPS liegt dauerhaft woanders: neu einrasten
            if outlierJump == true { startAfterJump(at: t, tuning: tuning) } else { kfV = 0 }
            kfH = z; p00 = r; p01 = 0; p11 = 1; outliers = 0; acceptedFixes = 1
            return true
        }
        outliers = 0
        acceptedFixes = (acceptedFixes ?? 0) + 1
        let k0 = a00 / s, k1 = a01 / s
        kfH = hp + k0 * y
        kfV += k1 * y
        p00 = (1 - k0) * a00
        p01 = (1 - k0) * a01
        p11 = a11 - k1 * a01
        return true
    }

    /// Die GPS-Höhe geht nach einem unmöglichen Sprung woanders weiter: Der Sprung zählt keine Höhenmeter und belegt keinen
    /// Fehler des Barometers.
    private mutating func startAfterJump(at t: Double, tuning: VerticalTuning) {
        distrustUntil = t + tuning.altitudeJumpDistrust
        recentFixes = []
        pairs = []
        pendingSince = nil
        if mode == .gps { modeChanges += 1 }   // neuer Höhenverlauf für Höhenmeter und Steigrate
    }

    private func baroValue(at t: Double) -> Double? {
        guard let first = baroHistory.first, let last = baroHistory.last, t >= first.t - 1, t <= last.t + 1 else { return nil }
        guard let j = baroHistory.firstIndex(where: { $0.t >= t }) else { return last.h }
        if j == 0 { return first.h }
        let a = baroHistory[j - 1], b = baroHistory[j]
        let f = b.t > a.t ? (t - a.t) / (b.t - a.t) : 0
        return a.h + (b.h - a.h) * f
    }

    private mutating func check(at t: Double, previous: Double?, tuning: VerticalTuning) {
        guard let result = BaroCheck.evaluate(times: pairs.map(\.t), reference: pairs.map(\.reference),
                                              barometer: pairs.map(\.barometer), tuning: tuning,
                                              referenceNoise: Self.median(pairs.compactMap(\.noise))) else { return }
        lastCheck = result
        let target: AltitudeSource?
        switch mode {
        case .barometer? where result.isImplausible(tuning): target = .gps
        case .gps? where result.isPlausible(tuning): target = .barometer
        default: target = nil
        }
        guard let target else { pendingSince = nil; return }
        let since = pendingSince ?? t
        pendingSince = since
        if t - since >= tuning.confirmTime {
            pendingSince = nil
            setMode(target, at: t, from: previous ?? altitude, tuning: tuning)
        }
    }

    /// Wechselt den Modus, ohne dass die Höhe springt.
    private mutating func setMode(_ new: AltitudeSource, at t: Double, from previous: Double?, tuning: VerticalTuning) {
        guard mode != new else { return }
        let old = mode
        mode = new
        guard old != nil else { return }
        modeChanges += 1
        switch new {
        case .gps:
            // Unterschied zur GPS-Höhe klingt langsam ab
            if let previous, let g = gpsHeight {
                transitionOffset = previous - g; transitionStart = t; transitionTau = tuning.transitionTime
            }
        case .barometer:
            if let previous, let rel { offset = previous - rel; offsetFinal = true; lastOffsetUpdate = t }
            transitionOffset = 0; transitionStart = nil
        }
    }

    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
