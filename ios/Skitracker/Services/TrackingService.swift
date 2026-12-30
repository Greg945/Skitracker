import Foundation
import Observation

/// Steuert die Aufzeichnung eines Skitags: Sensoren → Engine → Speicher, plus Live-Werte für die UI.
/// Läuft auch im Hintergrund weiter; die UI wird dann nicht aktualisiert (Akku).
@Observable
final class TrackingService {
    enum State: Equatable { case idle, starting, recording }

    private(set) var state: State = .idle
    /// Der Tag wird gerade ausgewertet (`finish`), es kommt nichts mehr dazu.
    private(set) var isFinishing = false
    /// Gedrosselte Kopie der Kennzahlen für die Anzeige.
    private(set) var metrics = TrackingMetrics()
    private(set) var lastAccuracy: Double?
    /// Mittlere GPS-Genauigkeit (m), wenn der Empfang in der Fahrt schon länger schlecht ist; sonst nil.
    private(set) var poorReception: Double?
    @ObservationIgnored private var reception = ReceptionMonitor()
    private(set) var activeDayID: UUID?
    private(set) var sourceName = ""
    private(set) var errorMessage: String?
    private(set) var resumedAfterRestart = false
    /// Abschnitte des laufenden Tages (gedrosselt neu berechnet, nur bei sichtbarer UI).
    private(set) var segments: [Segment] = [] { didSet { summary = DaySummary(segments: segments) } }
    /// Zu `segments`, einmal je Änderung gerechnet: Die Tafel fragt mehrmals je Zeichnen danach.
    private(set) var summary = DaySummary(segments: [])
    /// Zählt hoch, wenn die Live-Abschnitte (und damit der Track) neu berechnet wurden.
    private(set) var trackRevision = 0
    /// Alle Punkte des laufenden Tages (für die Karte).
    var livePoints: [TrackPoint] { dayPoints }
    /// Was man gerade macht (letzter Abschnitt).
    /// Kurz nach dem Einsteigen gilt die Fahrt in der Erkennung noch als Gehen; folgt man einer Trasse bergauf, ist es der Lift.
    var currentActivity: SegmentKind? { state == .recording ? (liftStatus != nil ? .lift : segments.last?.kind) : nil }
    /// Zustand der Akku-Steuerung (Fahrt, Lift, Auto-Pause) und die aktuelle GPS-Einstellung.
    private(set) var powerState: PowerPolicy.State = .moving
    private(set) var locationConfiguration: LocationConfiguration = .balanced
    /// Warum der Tag zuletzt automatisch beendet wurde (für den Hinweis auf „Heute“).
    private(set) var autoStopReason: AutoStopRule.Reason?
    /// Rohwerte aller Sensoren der laufenden Aufzeichnung (gedrosselt, für die Entwickler-Ansicht).
    private(set) var sensors = SensorSnapshot()
    /// Modus der laufenden (oder letzten) Aufzeichnung: Skitag oder Testmodus Gehen.
    private(set) var mode: TrackingMode = .ski
    /// Technik live (Aufkantwinkel, G-Kraft, Kurven, Sprünge), gedrosselt veröffentlicht.
    private(set) var technique = LiveTechnique()
    /// Faktor der Live-Kurvenlage (Bahn-/iPhone-Drehrate, 1 = noch keine fusionierte Abfahrt heute).
    private(set) var liveBodyTurnRatio = 1.0
    @ObservationIgnored private var workingTechnique = LiveTechnique()
    /// Ob das Barometer in der letzten Aufnahme nicht reagiert hat, und das neue Urteil am Ende einer Aufnahme.
    @ObservationIgnored var barometerSuspect: () -> Bool = { false }
    /// Schalter „Barometer benutzen“; aus = Höhe nur aus dem GPS.
    @ObservationIgnored var usesBarometer: () -> Bool = { true }
    @ObservationIgnored var onBarometerVerdict: ((_ works: Bool) -> Void)?
    /// Letzter Standort der laufenden Aufzeichnung (ungedrosselt, auch im Hintergrund), für die Freunde.
    @ObservationIgnored private(set) var latestLocation: LocationReading?
    /// Alle paar Sekunden während der Aufzeichnung, auch im Hintergrund.
    @ObservationIgnored var onHeartbeat: (() -> Void)?
    /// Ereignis-Protokoll (GPS-Raten, Lücken, Neustarts).
    @ObservationIgnored var log: (RecordingLog.Tag, String) -> Void = { _, _ in }
    @ObservationIgnored private var lastLogSummary = Date.distantPast
    @ObservationIgnored private var loggedAltitudeSource: AltitudeSource?
    /// Kurzer Stand ins Protokoll höchstens so oft, s; GPS-Lücken in Fahrt ab `logGap` s.
    static let logInterval: TimeInterval = 600
    static let logGap: TimeInterval = 15
    /// Verworfene Tempo-Sprünge der laufenden Aufnahme.
    var rejectedSpeedCount: Int { engine.rejectedSpeedCount }
    /// Eine Aufzeichnung beginnt oder wird nach einem Neustart fortgesetzt.
    @ObservationIgnored var onBegan: (() -> Void)?
    @ObservationIgnored private var lastHeartbeat = Date.distantPast
    static let heartbeatInterval: TimeInterval = 3
    /// Liefert den Modus für einen neuen Tag (aus den Einstellungen).
    @ObservationIgnored var trackingMode: () -> TrackingMode = { .ski }

    /// Wird von der App gesetzt (scenePhase). Unsichtbar = keine UI-Updates.
    var isUIVisible = true {
        didSet { if isUIVisible { publish() } }
    }

    @ObservationIgnored private let repository: DayRepository
    @ObservationIgnored private let makeSources: () async throws -> [any SensorSource]
    @ObservationIgnored private var engine = TrackingEngine()
    @ObservationIgnored private var day: SkiDayRecord?
    @ObservationIgnored private var hub: SensorHub?
    @ObservationIgnored private var consumer: Task<Void, Never>?
    @ObservationIgnored private var lastFlush = Date.distantPast
    @ObservationIgnored private var lastPublish = Date.distantPast
    @ObservationIgnored private var latestAccuracy: Double?
    @ObservationIgnored private var workingSensors = SensorSnapshot()
    /// Alle Punkte des laufenden Tages, für die Live-Erkennung der Abschnitte.
    @ObservationIgnored private var dayPoints: [TrackPoint] = []
    @ObservationIgnored private var lastDetection = Date.distantPast
    @ObservationIgnored private var policy = PowerPolicy()
    @ObservationIgnored private var configurables: [any LocationConfigurable] = []
    @ObservationIgnored private var pausables: [any MotionPausable] = []
    @ObservationIgnored private var motionSources: [any MotionConfigurable] = []
    /// Akkustand (0…1, nil beim Laden/unbekannt) und Stromsparmodus, für „Automatisch sparen“.
    @ObservationIgnored var deviceState: () -> (battery: Double?, lowPowerMode: Bool) = { (nil, false) }
    /// Warum gerade gespart wird (nil = gar nicht).
    private(set) var savingReason: PowerSettings.AutoSave.Reason?
    @ObservationIgnored private var lastAutoSaveCheck = Date.distantPast
    static let autoSaveInterval: TimeInterval = 60
    /// Wird nach dem Beenden eines Tages gerufen (z. B. „Maximal für heute“ zurücksetzen).
    @ObservationIgnored var onDayFinished: ((UUID?) -> Void)?
    /// Gerade beendeter Tag, für den Rückblick; die Oberfläche setzt ihn zurück.
    var finishedDayID: UUID?
    /// Liefert die aktuellen Einstellungen (aus `PowerSettingsStore`).
    @ObservationIgnored var powerSettings: () -> PowerSettings = { .standard }
    @ObservationIgnored var automationSettings: () -> AutomationSettings = { .standard }
    /// Skigebiet für den Auto-Stopp (verlassen = Tag beenden).
    @ObservationIgnored var resortRegion: ResortRegion?
    @ObservationIgnored var valleyLevel: ValleyLevel?
    /// Der Skitag ist wohl vorbei, läuft aber noch, weil der Auto-Stopp aus ist (einmal je Tag).
    @ObservationIgnored var onForgottenStop: (() -> Void)?
    /// Ansage im Lift über die Abfahrt davor; nil = ausgeschaltet, dann wird nichts gerechnet.
    @ObservationIgnored var announceRun: () -> ((String) -> Void)? = { nil }
    /// Eine Abfahrt ist sicher zu Ende (Anstehen, Lift, längere Pause), auch in der Tasche: Abschnitte ab dieser Abfahrt und alle Punkte.
    @ObservationIgnored var onRunFinished: (([Segment], [TrackPoint]) -> Void)?
    /// Der Tag wurde von selbst beendet (Mitteilung).
    @ObservationIgnored var onAutoStop: ((AutoStopRule.Reason) -> Void)?
    /// Erkennt Talfahrten mit der Bahn, damit sie nicht als Abfahrt zählen.
    @ObservationIgnored var downhillRides: DownhillRides?
    @ObservationIgnored var liftStops: LiftStops?
    @ObservationIgnored var liftProgress: LiftProgress?
    @ObservationIgnored var pisteMatcher: MapMatcher?
    /// `Piste.groupKey`, auf der man gerade ist (alle paar Sekunden, nur bei offener App).
    private(set) var currentPiste: String?
    /// Im Lift: wie weit es noch bis zur Station ist, sonst nil.
    private(set) var liftStatus: LiftProgress.Status?
    /// Wahrscheinlicher Sturz; die Oberfläche fragt „Alles in Ordnung?“.
    var fallAlert: FallDetector.Alert? {
        didSet {
            fallRaised = fallAlert == nil ? nil : fallAlert == oldValue ? fallRaised : .now
            storeOpenFall()
        }
    }
    /// Hier überlebt ein offener Hinweis den Neustart der App; nil = nicht merken (Tests).
    @ObservationIgnored var fallStore: UserDefaults?
    private static let openFallKey = "openFallAlert"

    private func storeOpenFall() {
        guard let fallStore else { return }
        guard let fallAlert, let fallRaised, let activeDayID else { fallStore.removeObject(forKey: Self.openFallKey); return }
        fallStore.set(try? JSONEncoder().encode(FallDetector.OpenAlert(dayID: activeDayID, alert: fallAlert, raised: fallRaised)), forKey: Self.openFallKey)
    }

    /// Nach einem Neustart mitten am Tag: Wer liegt und nicht antwortet, darf bei den Freunden nicht verschwinden.
    private func restoreOpenFall(dayID: UUID) {
        guard fallAlert == nil, let data = fallStore?.data(forKey: Self.openFallKey),
              let open = try? JSONDecoder().decode(FallDetector.OpenAlert.self, from: data), open.dayID == dayID else { return }
        fallAlert = open.alert
        fallRaised = open.raised   // die Zeit zum Antworten läuft weiter, nicht von vorn
        storeOpenFall()
        log(.safety, "Offener Hinweis nach Neustart wieder da")
    }
    /// Seit wann der Sturz-Hinweis ohne Antwort offen ist.
    @ObservationIgnored private(set) var fallRaised: Date?
    /// So lange hat man Zeit zu antworten, bevor die Freunde den Sturz sehen, s.
    static let fallAnswerTime: TimeInterval = 90
    /// Sturz, auf den niemand geantwortet hat (für die Freunde).
    var unansweredFall: Date? {
        guard let alert = fallAlert, let raised = fallRaised, Date.now.timeIntervalSince(raised) >= Self.fallAnswerTime else { return nil }
        // Gerade wieder in Fahrt: noch nichts melden, der Hinweis verschwindet gleich von selbst.
        if let r = latestLocation, fallDetector.isUsable(r), (r.speed ?? 0) >= fallDetector.tuning.recoveredSpeed,
           Date.now.timeIntervalSince(r.timestamp) < 15 { return nil }
        return alert.time
    }
    @ObservationIgnored var fallDetector = FallDetector()
    /// Wird bei einem Sturz-Hinweis aufgerufen (Mitteilung, falls die App im Hintergrund ist).
    @ObservationIgnored var onFall: ((FallDetector.Alert) -> Void)?
    /// Weitergefahren, ohne zu antworten: Der Hinweis ist hinfällig.
    @ObservationIgnored var onFallCleared: (() -> Void)?
    @ObservationIgnored var battery: BatteryMeter?
    /// Ein unbeantworteter Sturz hält den Skitag offen, denn mit ihm endete auch die Position für die Freunde. Höchstens so lange, s:
    /// Danach war es wohl ein übersehener Fehlalarm.
    static let fallKeepsRecording: TimeInterval = 12 * 3600

    static func mayEndAutomatically(fallRaised: Date?, now: Date) -> Bool {
        fallRaised.map { now.timeIntervalSince($0) >= fallKeepsRecording } ?? true
    }

    /// Wie lange der Akku noch reicht (jede Minute neu), nil ohne genug Messung oder beim Laden.
    private(set) var batteryOutlook: BatteryOutlook?
    @ObservationIgnored private var lastBatterySample = Date.distantPast
    /// Grund, warum ein Skitag gerade nicht beginnen kann (z. B. Standort abgelehnt).
    @ObservationIgnored var startBlocker: () -> String? = { nil }
    /// Liefert einen Rohdaten-Schreiber für die Aufzeichnung (nil = nicht mitschreiben).
    @ObservationIgnored var makeRecorder: () -> RawSensorRecorder? = { nil }
    /// Das letzte Sichern ging schief (z. B. Speicher voll).
    @ObservationIgnored private var saveFailed = false
    @ObservationIgnored private var recorder: RawSensorRecorder?
    /// Fusion je Abfahrt (FUSION_PLAN 5.1); nil = keine.
    @ObservationIgnored var fusion: FusionService?
    /// GPS und Barometer des laufenden Tages im Speicher (wenige MB), damit die Fusion nach einer
    /// Abfahrt nicht die ganze Rohdatei lesen muss.
    @ObservationIgnored private var dayLocations: [LocationReading] = []
    @ObservationIgnored private var dayAltitudes: [AltitudeReading] = []
    /// IMU-Pakete im Speicher, nur ohne Rohdatei (Replay), höchstens `memoryImuLimit` Sekunden.
    @ObservationIgnored private var memoryImu: [ImuBatch] = []
    static let memoryImuLimit: TimeInterval = 30 * 60
    /// Abfahrten, für die die Fusion schon angestoßen wurde (Start).
    @ObservationIgnored private var fusionTriggered: Set<Date> = []
    @ObservationIgnored private var autoStop = AutoStopRule()
    @ObservationIgnored private var remindedToStop = false
    private let announcementTuning = RunAnnouncement.Tuning()
    /// Wann im Lift als Nächstes nach einer Abfahrt zum Ansagen gesehen wird, und wie oft noch.
    @ObservationIgnored private var pendingAnnouncement: (at: Date, tries: Int)?
    @ObservationIgnored private var announcedRun: Date?
    @ObservationIgnored private var pendingFinish: (at: Date, tries: Int)?
    @ObservationIgnored private var finishedRun: Date?
    @ObservationIgnored private var lastMovement: Date?
    @ObservationIgnored private var leftResortAt: Date?
    @ObservationIgnored private var lastAutoStopCheck = Date.distantPast

    /// Live-Erkennung höchstens so oft, s.
    @ObservationIgnored var detectionInterval: TimeInterval = 3

    /// Speichern spätestens nach so vielen Sekunden bzw. Punkten.
    static let flushInterval: TimeInterval = 30
    static let flushPointLimit = 300

    init(repository: DayRepository, makeSources: @escaping () async throws -> [any SensorSource]) {
        self.repository = repository
        self.makeSources = makeSources
    }

    var isRecording: Bool { state == .recording }
    /// Tempo und Höchsttempo ungedrosselt, auch im Hintergrund (Sperrbildschirm), m/s.
    var liveSpeed: Double { engine.metrics.currentSpeed }
    var liveMaxSpeed: Double { engine.metrics.maxSpeed }
    var liveMetrics: TrackingMetrics { engine.metrics }
    /// Höhenmeter bergab auf Ski: die Summe der Abfahrten bis jetzt, wie später im Verlauf. Ohne Gondel ins Tal, Auto und Skibus.
    var skiDescent: Double {
        mode == .ski && !segments.isEmpty ? summary.runs.reduce(0) { $0 + $1.descent } : metrics.descent
    }
    /// Höchsttempo für die Anzeige: das der schnellsten Abfahrt, sonst stünde neben „65,6 km/h“ der Abfahrt „65,5“ für den Tag (der Tacho misst
    /// ungeglättet). Vor der ersten Abfahrt der Tacho.
    var topSpeed: Double { summary.runs.map(\.maxSpeed).max() ?? metrics.maxSpeed }
    /// Abfahrten bis jetzt; in der Tasche bei jeder Liftfahrt neu gezählt.
    @ObservationIgnored private(set) var liveRuns = 0

    /// Rohdaten-Dateien der laufenden Aufnahme (dürfen nicht gelöscht werden).
    var currentRawFiles: Set<URL> {
        guard let recorder else { return [] }
        return [recorder.url.standardizedFileURL, recorder.imuURL.standardizedFileURL]
    }

    /// Der Tag, der gerade aufgezeichnet wird.
    var activeDay: SkiDayRecord? { state == .recording ? day : nil }

    /// Wertet alle bisherigen Punkte der laufenden Aufnahme komplett aus (Erkennung und Zuordnung
    /// zu Pisten und Liften), abseits des Main Actors. Nur auf Abruf aus der Oberfläche, nie im
    /// Hintergrund: Die Aufnahme läuft dabei unverändert weiter, gespeichert wird nichts.
    func analyzeLiveDay() async -> TrackData? {
        guard state == .recording, dayPoints.count >= 2 else { return nil }
        let points = dayPoints
        let analyzer = repository.analyzer(for: mode)
        let result = await Task.detached(priority: .userInitiated) { analyzer.analyze(points) }.value
        return TrackData(points: points, segments: result.segments, resortID: result.resortID)
    }

    /// Pisten der fertigen Abfahrten für „Heutige Fahrten“, abseits des Main Actors. Schon Zugeordnetes in `known`
    /// wird nicht noch einmal gerechnet.
    func matchFinishedRuns(known: [Date: DayAnalyzer.FinishedRun], resort: Resort) async
        -> [Date: DayAnalyzer.FinishedRun] {
        guard state == .recording else { return known }
        let points = dayPoints, segments = segments
        return await Task.detached(priority: .utility) {
            DayAnalyzer.matchFinishedRuns(segments, known: known, points: points, resort: resort)
        }.value
    }

    // MARK: Steuerung

    func start() async {
        guard state == .idle else { return }
        if let reason = startBlocker() {   // „Heute“ zeigt dazu einen eigenen Hinweis
            log(.day, "nicht gestartet: \(reason)")
            return
        }
        state = .starting
        errorMessage = nil
        resumedAfterRestart = false
        autoStopReason = nil
        finishedDayID = nil
        do {
            mode = trackingMode()
            let day = try repository.startDay(at: .now, mode: mode)
            engine = TrackingEngine(tuning: trackingTuning(for: mode))
            liveBodyTurnRatio = engine.bodyTurnRatio
            dayPoints = []
            segments = []
            workingTechnique = LiveTechnique()
            do {
                try await begin(day: day)
            } catch {
                try? repository.delete(day)   // sonst setzt der nächste App-Start einen leeren Tag fort
                throw error
            }
        } catch {
            fail(error)
        }
    }

    /// So lange nach dem letzten Punkt geht ein Skitag auch über Mitternacht weiter, s.
    static let resumeOvernight: TimeInterval = 2 * 3600

    /// Ob ein offener Tag nicht mehr von heute ist, z. B. weil gestern der Akku leer war.
    static func isOver(lastPoint: Date, now: Date, calendar: Calendar = .current) -> Bool {
        !calendar.isDate(lastPoint, inSameDayAs: now) && now.timeIntervalSince(lastPoint) > resumeOvernight
    }

    /// Offene Tage von früher abschließen, sonst liefe der alte Skitag heute weiter und zwei Tage würden zu einem.
    private func closeOldDays(now: Date) {
        for day in ((try? repository.allDays()) ?? []).filter(\.isActive) {
            let points = repository.storedPoints(of: day)
            guard Self.isOver(lastPoint: points.last?.timestamp ?? day.startDate, now: now) else { continue }
            log(.day, "Skitag vom \(day.startDate.formatted(date: .abbreviated, time: .shortened)) nachträglich abgeschlossen, \(points.count) Punkte")
            do {
                if let last = points.last { try repository.closeLeftover(day, at: last.timestamp) } else { try repository.delete(day) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Nach einem App-Neustart eine laufende Aufzeichnung fortsetzen.
    /// DEVICE-VERIFY: Neustart im Hintergrund durch iOS (Standort-Relaunch).
    func restoreIfNeeded(now: Date = .now) async {
        guard state == .idle else { return }
        closeOldDays(now: now)
        guard let day = try? repository.activeDay() else { return }
        state = .starting
        mode = day.mode
        engine = repository.engine(of: day) ?? TrackingEngine(tuning: trackingTuning(for: mode))
        engine.barometerRestarted()
        liveBodyTurnRatio = engine.bodyTurnRatio
        dayPoints = repository.points(of: day)
        workingTechnique = LiveTechnique(points: dayPoints, tuning: mode.trackingTuning.motion)
        resumedAfterRestart = true
        do {
            try await begin(day: day)
            restoreOpenFall(dayID: day.id)
        } catch {
            fail(error)
        }
    }

    /// Beenden von Hand: Die Sensoren sind sofort aus und alles ist gesichert, die Auswertung des ganzen Tages läuft daneben. Sonst stünde die
    /// Oberfläche nach einem vollen Skitag still. Endet die App dabei, ist der Tag noch offen und wird wie nach jedem Abbruch fortgesetzt.
    func finish() async {
        guard state == .recording, !isFinishing, let day else { return }
        isFinishing = true
        defer { isFinishing = false }
        consumer?.cancel()
        consumer = nil
        hub?.stop()
        flush()
        let id = activeDayID, result = await repository.prepareFinish(day)
        guard state == .recording, activeDayID == id else { return }   // inzwischen anders beendet, z. B. über Siri
        stop(prepared: result)
    }

    /// Beendet sofort (Siri, Auto-Stopp, Ende eines Replays).
    func stop() { stop(prepared: nil) }

    private func stop(prepared: DayAnalyzer.Result?) {
        guard state != .idle else { return }
        logSummary()
        log(.day, "beendet (\(mode.rawValue))")
        battery?.end(key: policy.settings.batteryKey())
        consumer?.cancel()
        consumer = nil
        hub?.stop()
        hub = nil
        let imuFiles = recorder.map { [$0.imuURL] } ?? []
        recorder?.close()
        recorder = nil
        if let works = engine.verticalEstimator.barometerWorks(tuning: .standard) { onBarometerVerdict?(works) }
        if let day {
            do {
                try repository.finish(day, engine: engine, remaining: engine.drainPoints(), prepared: prepared)
            } catch {
                errorMessage = error.localizedDescription
            }
            // Fusion am Tagesende (oder die letzte Abfahrt bei „nach jeder Abfahrt“)
            let plan = policy.plan
            if plan.fusionEnabled, plan.fusion == .afterRun || plan.fusion == .dayEnd, let fusion {
                let source = FusionService.Source.memory(locations: dayLocations, altitudes: dayAltitudes,
                                                         batches: memoryImu, imuFiles: imuFiles)
                let restarted = resumedAfterRestart
                Task { await fusion.fuseDay(day, source: restarted ? nil : source) }
            }
        }
        dayLocations = []
        dayAltitudes = []
        memoryImu = []
        let finished = day?.id
        // Ein Fehlstart ist kein Skitag: kein Rückblick auf leere Werte.
        if mode == .ski, !segments.isEmpty || (day?.runCount ?? 0) > 0 { finishedDayID = finished }
        day = nil
        activeDayID = nil
        dayPoints = []
        segments = []
        liftStatus = nil
        currentPiste = nil
        workingTechnique = LiveTechnique()
        state = .idle
        publish()
        onDayFinished?(finished)
    }

    /// Speichert sofort (z. B. wenn die App in den Hintergrund geht).
    func flush() {
        guard let day, state == .recording else { return }
        lastFlush = .now   // auch nach einem Fehler: sonst käme der nächste Versuch mit jedem Messwert
        do {
            try repository.append(engine.drainPoints(), engine: engine, to: day)
            if saveFailed { log(.day, "Sichern klappt wieder"); errorMessage = nil }
            saveFailed = false
        } catch {
            // Die Punkte bleiben im Speicher vorgemerkt und gehen mit dem nächsten Sichern mit.
            if !saveFailed { log(.day, "Sichern fehlgeschlagen: \(error.localizedDescription)") }
            saveFailed = true
            errorMessage = String(localized: "Der Skitag lässt sich gerade nicht sichern (\(error.localizedDescription)). Es wird weiter versucht.")
        }
        recorder?.flush()
    }

    // MARK: Intern

    private func trackingTuning(for mode: TrackingMode) -> TrackingTuning {
        var t = mode.trackingTuning
        t.vertical.barometerSuspect = barometerSuspect()
        return t
    }

    private func begin(day: SkiDayRecord) async throws {
        saveFailed = false
        let sources = try await makeSources()
        self.day = day
        activeDayID = day.id
        sourceName = sources.map(\.name).joined(separator: ", ")
        // Akku-Steuerung: beginnt mit „in Bewegung“, damit der erste Punkt genau ist.
        savingReason = nil
        lastAutoSaveCheck = .distantPast
        checkAutoSave(force: true)
        var powerTuning = mode.powerTuning
        powerTuning.vertical.barometerSuspect = barometerSuspect()
        policy = PowerPolicy(settings: effectiveSettings(), tuning: powerTuning)
        configurables = sources.compactMap { $0 as? any LocationConfigurable }
        pausables = sources.compactMap { $0 as? any MotionPausable }
        motionSources = sources.compactMap { $0 as? any MotionConfigurable }
        applyConfiguration(policy.configuration)
        powerState = policy.state
        lastMovement = nil
        leftResortAt = nil
        remindedToStop = false
        pendingAnnouncement = nil
        announcedRun = nil
        pendingFinish = nil
        finishedRun = nil
        latestLocation = nil
        reception = ReceptionMonitor()
        workingSensors = SensorSnapshot()
        workingSensors.verticalTuning.barometerSuspect = barometerSuspect()
        applyBarometerSetting()   // auch nach einem Neustart der App: der gespeicherte Zustand kennt nur den alten Schalter
        recorder?.close()
        recorder = makeRecorder()
        if let recorder { repository.setRawReplay(recorder.url.lastPathComponent, for: day) }
        dayLocations = []
        dayAltitudes = []
        memoryImu = []
        fusionTriggered = []
        battery?.begin()
        batteryOutlook = nil
        lastBatterySample = .distantPast
        let hub = SensorHub(sources: sources)
        self.hub = hub
        let stream = hub.start()
        state = .recording
        lastLogSummary = .now
        loggedAltitudeSource = nil
        log(.day, "\(resumedAfterRestart ? "nach Neustart fortgesetzt, \(dayPoints.count) Punkte" : "gestartet") | \(mode.rawValue) | Profil \(policy.settings.activeProfile().rawValue) | Barometer \(usesBarometer() ? "an" : "aus") | \(sourceName)")
        lastFlush = .now
        lastDetection = .distantPast
        liveRuns = 0
        publish()
        onBegan?()
        consumer = Task { [weak self] in
            for await event in stream {
                self?.handle(event)
            }
            // Quelle zu Ende (z. B. Replay fertig): Tag abschließen.
            if let self, self.state == .recording, !Task.isCancelled { self.stop() }
        }
    }

    /// Neue Einstellungen (z. B. anderes Akku-Profil) sofort übernehmen.
    func settingsChanged() {
        guard state == .recording else { return }
        let new = effectiveSettings()
        let oldKey = policy.settings.batteryKey()
        if new.batteryKey() != oldKey { battery?.split(key: oldKey) }
        policy.settings = new
        applyBarometerSetting()
        applyConfiguration(policy.configuration)
    }

    /// Gilt sofort, auch mitten im Skitag: Der Wechsel geht ohne Sprung in der Höhe (`VerticalEstimator`).
    private func applyBarometerSetting() {
        let uses = usesBarometer()
        engine.tuning.vertical.usesBarometer = uses
        policy.tuning.vertical.usesBarometer = uses
        workingSensors.verticalTuning.usesBarometer = uses
    }

    private func applyConfiguration(_ c: LocationConfiguration) {
        if c != locationConfiguration, state == .recording {
            log(.gps, "\(c.accuracy.rawValue), Mindestabstand \(Int(c.distanceFilter)) m (Zustand \(policy.state.rawValue))")
        }
        locationConfiguration = c
        engine.gpsDistanceFilter = c.distanceFilter
        for source in configurables { source.configuration = c }
        updateMotionPause()
    }

    /// Bewegungssensoren laut Plan: Rate und Rohdaten, und nur in Bewegung (Abfahrt), außer der Plan
    /// will sie auch im Lift und in Pausen (Sturz-Hinweis, „Maximal“).
    private func updateMotionPause() {
        let plan = policy.plan
        for source in motionSources where source.motionLevel != plan.motion { source.motionLevel = plan.motion }
        let paused = !policy.motionActive
        for source in pausables where source.isPaused != paused { source.isPaused = paused }
    }

    private func checkFall(_ event: SensorEvent) -> FallDetector.Alert? {
        switch event {
        case .location(let r): fallDetector.process(r)
        case .altitude(let r): fallDetector.process(r)
        default: nil
        }
    }

    private func handle(_ event: SensorEvent) {
        workingSensors.record(event)
        switch event {
        case .location(let r):
            if let last = dayLocations.last?.timestamp, powerState == .moving, r.timestamp.timeIntervalSince(last) >= Self.logGap {
                log(.gps, "Lücke \(Int(r.timestamp.timeIntervalSince(last))) s in Fahrt, danach ±\(Int(r.horizontalAccuracy)) m")
            }
            dayLocations.append(r)
        case .altitude(let r): dayAltitudes.append(r)
        case .imu(let b) where recorder == nil:
            memoryImu.append(b)
            if let first = memoryImu.first, b.timestamp.timeIntervalSince(first.timestamp) > Self.memoryImuLimit {
                memoryImu.removeFirst()
            }
        default: break
        }
        let motionWasActive = policy.motionActive
        if let c = policy.process(event) { applyConfiguration(c) }
        if policy.motionActive != motionWasActive { updateMotionPause() }
        if powerState != policy.state {
            let wasMoving = powerState == .moving
            powerState = policy.state
            updateMotionPause()
            if wasMoving, powerState == .lift {
                if !isUIVisible { liveRuns = detectSegments().count { $0.kind == .run } }
                fuseFinishedRun(at: event.timestamp)
            }
            pendingAnnouncement = powerState == .lift && mode == .ski
                ? (event.timestamp + announcementTuning.delay, announcementTuning.tries) : nil
            // Beim Umsteigen vom Anstehen in den Lift bleibt die Frage offen, erst in Fahrt verfällt sie.
            pendingFinish = powerState != .moving && mode == .ski ? (event.timestamp + Self.finishDelay, Self.finishTries) : nil
        }
        if let point = engine.process(event) {
            dayPoints.append(point)
            workingTechnique.add(point, tuning: mode.trackingTuning.motion)
            if point.speed >= mode.movementSpeed { lastMovement = point.timestamp }
            if mode.usesSkiSafetyRules, let region = resortRegion {
                if region.contains(point.coordinate) { leftResortAt = nil }
                else if leftResortAt == nil { leftResortAt = point.timestamp }
            }
        }
        if let source = engine.metrics.altitudeSource, source != loggedAltitudeSource {
            log(.altitude, "Quelle \(source == .gps ? "GPS" : "Barometer")" + (engine.metrics.barometerSlope.map { String(format: ", k = %.2f", $0) } ?? ""))
            loggedAltitudeSource = source
        }
        if Date.now.timeIntervalSince(lastLogSummary) >= Self.logInterval { logSummary() }
        checkAnnouncement(at: event.timestamp)
        checkFinishedRun(at: event.timestamp)
        checkAutoStop(at: event.timestamp)
        checkAutoSave()
        sampleBattery()
        recorder?.record(event)
        if case .motion(let m) = event { fallDetector.noteMotion(m) }
        if case .location(let r) = event {
            latestAccuracy = r.horizontalAccuracy
            let wasPoor = reception.poorAccuracy != nil
            // Absichtlich grob eingestelltes GPS ist kein schlechter Empfang
            reception.add(accuracy: r.horizontalAccuracy, at: r.timestamp,
                          isRiding: powerState == .moving && locationConfiguration.accuracy != .hundredMeters)
            if wasPoor != (reception.poorAccuracy != nil) {
                log(.gps, reception.poorAccuracy.map { "Empfang anhaltend schlecht, im Mittel ±\(Int($0)) m" } ?? "Empfang wieder gut")
            }
            latestLocation = r
            if let alert = fallAlert, fallDetector.hasRecovered(from: alert, r) {
                fallAlert = nil
                log(.safety, "Hinweis zurückgenommen: wieder in Fahrt")
                onFallCleared?()
            }
        }
        if mode.usesSkiSafetyRules, automationSettings().fallHint, let alert = checkFall(event) {
            fallAlert = alert
            log(.safety, "Hinweis: aus \(Int(alert.speedBefore * 3.6)) km/h abrupt angehalten")
            onFall?(alert)
        }
        let now = Date.now
        if now.timeIntervalSince(lastHeartbeat) >= Self.heartbeatInterval {
            lastHeartbeat = now
            onHeartbeat?()
        }
        if now.timeIntervalSince(lastFlush) >= Self.flushInterval
            || engine.pendingPointCount >= Self.flushPointLimit {
            flush()
        }
        if isUIVisible, now.timeIntervalSince(lastPublish) >= 0.1 { publish() }
    }

    /// Einstellungen mit „Automatisch sparen“ (FUSION_PLAN 3.5).
    private func effectiveSettings() -> PowerSettings {
        let s = powerSettings()
        return savingReason != nil ? s.saving() : s
    }

    private func sampleBattery(now: Date = .now) {
        guard let battery, now.timeIntervalSince(lastBatterySample) >= Self.autoSaveInterval else { return }
        lastBatterySample = now
        let outlook = battery.sample(key: policy.settings.batteryKey(), now: now)
        if outlook != batteryOutlook { batteryOutlook = outlook }
    }

    /// Höchstens einmal pro Minute Akku und Stromsparmodus prüfen. Wegen wenig Akku bleibt es bis
    /// zum Ende des Tages beim Sparen; der Stromsparmodus gilt, solange er an ist.
    private func checkAutoSave(force: Bool = false) {
        let settings = powerSettings()
        guard settings.autoSave.isEnabled else {
            if savingReason != nil { savingReason = nil; if state == .recording { settingsChanged() } }
            return
        }
        let now = Date.now
        guard force || now.timeIntervalSince(lastAutoSaveCheck) >= Self.autoSaveInterval else { return }
        lastAutoSaveCheck = now
        let device = deviceState()
        var reason = settings.autoSave.reason(battery: device.battery, lowPowerMode: device.lowPowerMode)
        if case .lowBattery = savingReason, reason == nil { reason = savingReason }
        guard reason != savingReason else { return }
        savingReason = reason
        log(.power, "Automatisch sparen: \(reason.map { "\($0)" } ?? "aus")")
        if state == .recording { settingsChanged() }
    }

    /// Im Lift: die gerade beendete Abfahrt fusionieren (Plan „nach jeder Abfahrt“).
    /// Verhältnis Bahn-/iPhone-Drehrate aus einer fusionierten Abfahrt des laufenden Tages: Die
    /// Live-Kurvenlage nutzt es ab dem nächsten Punkt (FUSION_PLAN 10, Nacharbeit 2).
    func addBodyTurnRatio(_ ratio: Double, dayID: UUID) {
        guard state == .recording, day?.id == dayID else { return }
        engine.addBodyTurnRatio(ratio)
        liveBodyTurnRatio = engine.bodyTurnRatio
    }

    private func fuseFinishedRun(at time: Date) {
        let plan = policy.plan
        guard plan.fusionEnabled, plan.fusion == .afterRun, let fusion, let day else { return }
        let segments = detectSegments()
        guard let run = segments.last(where: { $0.kind == .run && $0.end < time }),
              !fusionTriggered.contains(run.start) else { return }
        fusionTriggered.insert(run.start)
        recorder?.flush()
        let from = run.start.addingTimeInterval(-60)
        fusion.fuseRun(start: run.start, end: run.end, dayID: day.id, source: .memory(
            locations: dayLocations.filter { $0.timestamp >= from },
            altitudes: dayAltitudes.filter { $0.timestamp >= from },
            batches: memoryImu.filter { $0.timestamp >= from },
            imuFiles: recorder.map { [$0.imuURL] } ?? []))
    }

    private func checkAnnouncement(at time: Date) {
        guard let pending = pendingAnnouncement, time >= pending.at else { return }
        pendingAnnouncement = nil
        guard let announce = announceRun() else { return }
        guard let run = RunAnnouncement.latest(in: detectSegments(), tuning: announcementTuning) else {
            if pending.tries > 1 { pendingAnnouncement = (time + announcementTuning.delay, pending.tries - 1) }
            return
        }
        guard run.start != announcedRun else { return }
        announcedRun = run.start
        announce(run.text)
    }

    /// Alle 20 s nachsehen, bis die Abfahrt fest zu Ende ist, höchstens 4 Minuten je Halt.
    private static let finishDelay: TimeInterval = 20, finishTries = 12

    private func checkFinishedRun(at time: Date) {
        guard let onRunFinished, let pending = pendingFinish, time >= pending.at else { return }
        pendingFinish = nil
        let segments = detectSegments()
        guard let index = RatingPrompt.finishedRun(in: segments), segments[index].start != finishedRun else {
            if pending.tries > 1 { pendingFinish = (time + Self.finishDelay, pending.tries - 1) }
            return
        }
        finishedRun = segments[index].start
        onRunFinished(Array(segments[index...]), dayPoints)
    }

    private var isOnMountain: Bool {
        guard mode == .ski, let valleyLevel, let p = dayPoints.last else { return false }
        return valleyLevel.isOnMountain(p.coordinate, altitude: engine.metrics.currentAltitude ?? p.altitude)
    }

    /// Höchstens einmal pro Minute (Sensorzeit) prüfen, ob der Tag automatisch enden soll.
    private func checkAutoStop(at time: Date) {
        guard time.timeIntervalSince(lastAutoStopCheck) >= 60 else { return }
        lastAutoStopCheck = time
        // Ohne Bewegung seit dem (Neu-)Start zählt die Ruhe ab jetzt, nicht ab Tagesbeginn: Sonst endet der Tag nach einem Neustart sofort.
        if lastMovement == nil { lastMovement = time }
        guard Self.mayEndAutomatically(fallRaised: fallRaised, now: .now) else { return }
        if let lastMovement, autoStop.isForgotten(now: time, lastMovement: lastMovement) {
            finishAutomatically(.forgotten)
            return
        }
        if let reason = autoStop.shouldStop(now: time, lastMovement: lastMovement,
                                            leftResortAt: leftResortAt, onMountain: isOnMountain) {
            guard automationSettings().autoStop else {
                // Nicht eingeschaltet: nur einmal erinnern
                if !remindedToStop { remindedToStop = true; onForgottenStop?() }
                return
            }
            finishAutomatically(reason)
        }
    }

    private func finishAutomatically(_ reason: AutoStopRule.Reason) {
        log(.day, "Auto-Stopp: \(reason.rawValue)")
        stop()
        autoStopReason = reason
        onAutoStop?(reason)
    }

    /// Stand der Aufnahme in einer Protokoll-Zeile.
    private func logSummary() {
        lastLogSummary = .now
        let m = engine.metrics, device = deviceState()
        log(.power, "Akku \(device.battery.map { "\(Int(($0 * 100).rounded())) %" } ?? "–")\(device.lowPowerMode ? ", Stromsparmodus" : "") | Wärme \(ProcessInfo.processInfo.thermalState.rawValue) | \(m.pointCount) Punkte, \(m.rejectedCount) Orte und \(engine.rejectedSpeedCount) Tempowerte verworfen | ±\(Int(latestAccuracy ?? -1)) m")
    }

    /// Zusammenfassung bis jetzt, frisch gerechnet (Siri fragt auch, wenn die Oberfläche seit Stunden zu ist).
    func currentSummary() -> DaySummary { DaySummary(segments: currentSegments()) }
    func currentSegments() -> [Segment] { detectSegments() }

    private func detectSegments() -> [Segment] {
        DayAnalyzer.liveSegments(dayPoints, tuning: mode.segmentTuning, downhill: downhillRides, stops: mode == .ski ? liftStops : nil)
    }

    private func publish() {
        metrics = engine.metrics
        lastAccuracy = latestAccuracy
        if poorReception != reception.poorAccuracy { poorReception = reception.poorAccuracy }
        sensors = workingSensors
        if technique != workingTechnique { technique = workingTechnique }
        lastPublish = .now
        if state == .recording, !isEvaluating, lastPublish.timeIntervalSince(lastDetection) >= detectionInterval {
            lastDetection = lastPublish
            evaluate()
        }
    }

    /// Ab so vielen Punkten rechnet die Live-Auswertung neben dem Hauptthread: Am Ende eines langen Tages dauert sie so lange wie ein
    /// gezeichnetes Bild, und Karte und Tafel würden alle 3 s kurz haken.
    @ObservationIgnored var backgroundEvaluationPoints = 4_000
    @ObservationIgnored private var isEvaluating = false

    private func evaluate() {
        let isSki = mode == .ski
        let live = LiveEvaluation(tuning: mode.segmentTuning, downhill: downhillRides, stops: isSki ? liftStops : nil,
                                  progress: isSki ? liftProgress : nil, matcher: isSki ? pisteMatcher : nil)
        guard dayPoints.count >= backgroundEvaluationPoints else { return show(live.run(dayPoints)) }
        isEvaluating = true
        let points = dayPoints, id = day?.id
        Task {
            let result = await Task.detached(priority: .userInitiated) { live.run(points) }.value
            isEvaluating = false
            // Inzwischen beendet oder ein neuer Tag: Das Ergebnis gehört nicht mehr hierher.
            guard state == .recording, day?.id == id else { return }
            show(result)
        }
    }

    private func show(_ result: LiveEvaluation.Result) {
        segments = result.segments
        liveRuns = result.segments.count { $0.kind == .run }
        if result.lift != liftStatus { liftStatus = result.lift }
        if result.piste != currentPiste { currentPiste = result.piste }
        trackRevision += 1
    }

    private func fail(_ error: any Error) {
        errorMessage = error.localizedDescription
        hub?.stop()
        hub = nil
        recorder?.close()
        recorder = nil
        state = .idle
    }
}
