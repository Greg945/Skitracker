import Foundation
import Observation
import SwiftData
import UIKit

/// Steckt die Abhängigkeiten der App zusammen. Features bekommen alles über diese Umgebung,
/// nie über direkte Initialisierung von Infrastruktur. So lassen sich Live, Replay und
/// Preview austauschen, ohne Features zu ändern.
@Observable
final class AppEnvironment {
    let permissions: PermissionsService
    let replayCatalog: ReplayCatalog
    /// Rohdaten (Replays, IMU) in „Dokumente/Replays“: Platz und Aufräumen.
    let rawData: RawDataStore
    let modelContainer: ModelContainer
    let repository: DayRepository
    let backup: BackupService
    /// Fusion je Abfahrt (GPS + Bewegungssensoren, geglättet).
    let fusion: FusionService
    @ObservationIgnored private(set) var tracking: TrackingService!
    let settings: TrackingSourceSettings
    /// Akku-Profil, Auto-Pause, Auto-Start/-Stopp, gemessener Verbrauch.
    let power: PowerSettingsStore
    @ObservationIgnored private(set) var autoStart: AutoStartService!
    /// Eigener Standort und Blickrichtung für den Pistenplan.
    let compass = LiveCompass()
    /// Karte: Online-Details außerhalb der Offline-Daten.
    let mapSettings: MapSettings
    /// Ablauf der kostenlosen Signatur (7 Tage): Warnung und Erinnerung.
    let signature: SignatureService
    /// Wetter am Skigebiet (Tal und Berg), zwischengespeichert.
    let weather: WeatherService
    /// Dein Profil für die Freunde und der Beispielfreund.
    let crew: CrewStore
    /// Freunde und ihre Live-Positionen über den eigenen Server.
    let crewLive: CrewLiveService
    /// Dein Profilbild, bleibt auf dem iPhone.
    let profilePhoto: ProfilePhotoStore
    /// Deine Pisten-Bewertungen.
    let ratings: RatingStore
    /// Fragt nach jeder Abfahrt nach Sternen.
    let ratingPrompt: RatingPromptService
    @ObservationIgnored private var crewUsesCompass = false
    /// Navigation auf der Piste.
    let navigation: NavigationService
    /// Hütten, WCs und Pistenrettung im Skigebiet.
    let places: [ResortPlace]
    /// Speisekarten und Infos zu den Hütten, nach `ResortPlace.id`.
    let restaurants: [String: ResortRestaurant]
    /// Testfeature KI-Technikanalyse (Heute → Tools).
    let coach: CoachService
    /// Clip, der gerade aus einer anderen App geöffnet wurde.
    var openedClip: CoachEntry?
    /// Warum sich ein Clip nicht öffnen ließ.
    var clipError: String?
    /// Fortschritt im Snowboard-Kurs.
    let learn: LearnStore
    /// Ferienwohnung: Marker und Haltestelle.
    let home: HomeStore
    /// Beschreibt den Standort für den Notruf.
    let emergencyLocator: EmergencyLocator?
    /// Offene Lifte und Pisten, Lawinenstufe.
    let status: ResortStatusService
    /// Bis wann man für den Heimweg losmuss.
    let wayHome: WayHomeService
    /// Deine besten Zeiten je Piste, für den Vergleich mit Freunden.
    let pisteTimes: PisteTimeStore
    /// Fotos der Skitage.
    let dayPhotos: DayPhotoStore
    /// Neue Versionen auf GitHub.
    let updates: UpdateService
    /// Sicherung nach jedem Skitag.
    let autoBackup: AutoBackupService
    /// Technik-Werte je Skitag, damit Verlauf und Profil sofort da sind.
    @ObservationIgnored let techniqueCache = TechniqueTotals.Cache()
    /// Ereignis-Protokoll der Aufzeichnung.
    let recordingLog: RecordingLog
    @ObservationIgnored private var systemReports: SystemReports?
    /// Merkt, wenn eine laufende Aufzeichnung abreißt.
    @ObservationIgnored let recordingGuard = RecordingGuard()
    /// Tempo auf dem Sperrbildschirm.
    @ObservationIgnored let liveActivity = LiveActivityService()
    /// Sonne und Schatten auf den Pisten.
    @ObservationIgnored private(set) var sun: SunService!
    /// Aktueller Tab und Unter-Seiten.
    let router = AppRouter()
    /// Gesetzt, wenn die Datenbank nicht geöffnet werden konnte.
    let storageError: String?
    /// Hinweis, wenn am iPhone kaum noch Platz ist (`StorageSpace`).
    private(set) var storageWarning: String?
    /// Mitgelieferte Skigebiete (Pisten, Lifte, Karte).
    let resorts: [Resort]
    let resortError: String?

    init(inMemory: Bool = false,
         permissions: PermissionsService = PermissionsService(),
         replayCatalog: ReplayCatalog = ReplayCatalog(),
         defaults: UserDefaults = .standard) {
        self.permissions = permissions
        self.replayCatalog = replayCatalog
        recordingLog = RecordingLog(directory: inMemory ? nil : FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask).first?.appending(path: "Protokolle"))
        rawData = RawDataStore(directory: inMemory ? nil : replayCatalog.documentsDirectory)
        do {
            modelContainer = try PersistenceController.makeContainer(inMemory: inMemory)
            storageError = nil
        } catch {
            // Speicher kaputt: nicht abstürzen, aber deutlich anzeigen (nichts wird gespeichert).
            modelContainer = try! PersistenceController.makeContainer(inMemory: true)
            storageError = error.localizedDescription
        }
        repository = DayRepository(container: modelContainer)
        let loader = ResortLoader()
        var loaded: [Resort] = []
        var resortError: String?
        for id in loader.availableIDs() {
            do { loaded.append(try loader.load(id)) } catch { resortError = error.localizedDescription }
        }
        resorts = loaded
        self.resortError = resortError
        repository.analyzer.resortFor = { points in
            guard !points.isEmpty else { return nil }
            let mid = points[points.count / 2].coordinate
            return loaded.first { $0.manifest.contains(mid) }
        }
        repository.analyzer.terrain = loaded.first.flatMap { TerrainTiles.bundled(resortID: $0.id) }
        backup = BackupService(repository: repository)
        let settingsStore = inMemory ? Self.testDefaults() : defaults
        autoBackup = AutoBackupService(backup: backup, directory: inMemory ? nil : FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask).first?.appending(path: "Backups"), defaults: settingsStore)
        places = loaded.first.map { loader.places($0.id) } ?? []
        restaurants = loaded.first.map { loader.restaurants($0.id) } ?? [:]
        learn = LearnStore(defaults: settingsStore)
        home = HomeStore(defaults: settingsStore)
        emergencyLocator = loaded.first.map(EmergencyLocator.init(resort:))
        status = ResortStatusService(hours: loaded.first.flatMap { loader.liftHours($0.id) },
                                     cache: inMemory ? nil : ResortStatusService.defaultCache)
        wayHome = WayHomeService(defaults: settingsStore)
        updates = UpdateService(defaults: settingsStore, isEnabled: !inMemory)
        fusion = FusionService(repository: repository, directory: inMemory ? nil : replayCatalog.documentsDirectory)
        coach = CoachService(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appending(path: "Coach"),
                             defaults: settingsStore, repository: repository, fusion: fusion)
        signature = SignatureService()
        weather = WeatherService(points: loaded.first.flatMap(WeatherPoints.init(resort:)))
        settings = TrackingSourceSettings(defaults: defaults, isolated: inMemory)
        crew = CrewStore(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        profilePhoto = ProfilePhotoStore(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        crewLive = ProcessInfo.processInfo.arguments.contains("-crewSample")   // UI-Test: Freunde ohne Netz
            ? SampleCrewTransport.service()
            : CrewLiveService(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        ratings = RatingStore(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        pisteTimes = PisteTimeStore(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        dayPhotos = DayPhotoStore(directory: inMemory ? nil : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first)
        repository.onDeleted = { [dayPhotos] id in dayPhotos.deleteAll(of: id) }
        backup.ratings = ratings
        ratingPrompt = RatingPromptService(defaults: settingsStore)
        navigation = NavigationService(defaults: inMemory ? Self.testDefaults() : defaults)
        mapSettings = MapSettings(defaults: inMemory ? Self.testDefaults() : defaults)
        power = PowerSettingsStore(defaults: inMemory ? Self.testDefaults() : defaults)
        sun = SunService(resort: loaded.first, defaults: inMemory ? Self.testDefaults() : defaults) { [weak self] in
            self?.terrain(resortID: nil)
        }
        tracking = TrackingService(repository: repository) { [unowned self] in
            try await self.makeTrackingSources()
        }
        let power = self.power
        // UI-Tests: Profil vorgeben (z. B. `-powerProfile technique`)
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-powerProfile"), i + 1 < args.count,
           let profile = PowerProfile(rawValue: args[i + 1]) {
            power.power.profile = profile
        }
        tracking.powerSettings = { power.power }
        tracking.automationSettings = { power.automation }
        let modeSettings = settings
        tracking.trackingMode = { modeSettings.walkingTest ? .walkingTest : .ski }
        // Replays bringen ihr eigenes Barometer mit und sagen nichts über dieses iPhone
        tracking.barometerSuspect = { modeSettings.replayFileName == nil && modeSettings.barometerSuspect }
        tracking.usesBarometer = { modeSettings.usesBarometer }
        tracking.onBarometerVerdict = { works in
            if modeSettings.replayFileName == nil { modeSettings.barometerSuspect = !works }
        }
        let region = loaded.first.flatMap { ResortRegion.around($0.manifest) }
        tracking.resortRegion = region
        tracking.valleyLevel = loaded.first.map(ValleyLevel.init(resort:))
        tracking.onForgottenStop = {
            if modeSettings.replayFileName == nil { RecordingGuard.notifyStillRunning() }
        }
        tracking.onAutoStop = { reason in
            if modeSettings.replayFileName == nil { RecordingGuard.notifyAutoStop(reason) }
        }
        tracking.downhillRides = loaded.first.map { DownhillRides(lifts: $0.lifts) }
        tracking.liftStops = loaded.first.map { LiftStops(lifts: $0.lifts) }
        tracking.liftProgress = loaded.first.map { LiftProgress(lifts: $0.lifts) }
        tracking.pisteMatcher = loaded.first.map { MapMatcher.livePistes(of: $0) }
        tracking.battery = BatteryMeter(store: power)
        navigation.isOnLift = { [weak tracking] in tracking.map { $0.isRecording && $0.powerState == .lift } ?? false }
        // Ein Replay braucht keinen Standort
        tracking.startBlocker = { modeSettings.replayFileName == nil && permissions.locationProblem == .denied
            ? String(localized: "Ohne Standort kann kein Skitag beginnen. Erlaube ihn in den iOS-Einstellungen.") : nil }
        permissions.onLocationProblem = { [weak self] problem in
            guard let self, self.tracking.isRecording, modeSettings.replayFileName == nil else { return }
            self.recordingLog.add(.gps, "Standort \(problem == .denied ? "abgeschaltet" : "nur noch ungenau")")
            RecordingGuard.notifyLocationLost(problem)
        }
        tracking.fusion = fusion
        fusion.usesBarometer = { modeSettings.usesBarometer }
        fusion.onComputed = { [power] seconds in power.battery.recordFusion(seconds: seconds) }
        fusion.tuning = { modeSettings.walkingTest ? TrackingMode.walkingTest.trackingTuning.fusion : TrackingMode.ski.trackingTuning.fusion }
        fusion.turnTuning = { modeSettings.walkingTest ? TrackingMode.walkingTest.trackingTuning.turns : TrackingMode.ski.trackingTuning.turns }
        fusion.terrainFor = { [weak self] id in self?.terrain(resortID: id) }
        fusion.onFused = { [weak tracking] dayID, run in
            if let ratio = run.quality.bodyTurnRatio { tracking?.addBodyTurnRatio(ratio, dayID: dayID) }
        }
        coach.flush = { [weak tracking] in tracking?.flush() }
        coach.resortFor = { [weak self] id in self?.resort(id: id) ?? self?.defaultResort }
        coach.myName = { [crew] in crew.needsName ? nil : crew.myName }
        tracking.deviceState = {
            UIDevice.current.isBatteryMonitoringEnabled = true
            let level = Double(UIDevice.current.batteryLevel)
            let unplugged = UIDevice.current.batteryState == .unplugged
            return (level >= 0 && unplugged ? level : nil, ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        let sourceSettings = settings
        let rawDirectory = inMemory ? nil : replayCatalog.documentsDirectory
        tracking.makeRecorder = {
            // Mit gespeicherten IMU-Rohdaten (Technik, Maximal) immer mitschreiben: die Fusion braucht
            // GPS mit Kurs und Genauigkeiten aus der Rohdatei, nicht nur die Trackpunkte.
            let raw = sourceSettings.recordRawData || power.power.plan().motion.storesRaw
            guard sourceSettings.replayFileName == nil, raw, let dir = rawDirectory else { return nil }
            if let free = StorageSpace.available(), free < StorageSpace.critical { return nil }
            return try? RawSensorRecorder(directory: dir)
        }
        tracking.log = { [recordingLog] in recordingLog.add($0, $1) }
        if !inMemory { systemReports = SystemReports(log: recordingLog) }
        connectRatings(notifies: !inMemory)
        tracking.onBegan = { [weak self] in
            self?.ratingPrompt.reset()
            guard !inMemory, modeSettings.replayFileName == nil else { return }
            Task {
                await RecordingGuard.requestNotifications()
                if let self, self.tracking.isRecording { self.recordingGuard.begin() }
            }
        }
        tracking.onDayFinished = { [weak self, power] _ in
            self?.recordingGuard.end()
            self?.ratingPrompt.reset()
            if power.power.maximumForDay != nil { power.power.maximumForDay = nil }
            self?.liveActivity.end()
            Task {
                await self?.refreshCrewStats()
                await self?.autoBackup.run()
            }
        }
        liveActivity.isEnabled = { [mapSettings] in mapSettings.lockScreen }
        tracking.announceRun = { [weak navigation] in
            guard let navigation, navigation.announcesRuns else { return nil }
            return { navigation.announce($0) }
        }
        navigation.closingRisk = { [status] route, along, goalKey in
            RouteTimetable(route: route, along: along, goalKey: goalKey, at: .now, hours: status.hours, status: status.status)?.risk
        }
        navigation.closedGroups = { [status] in status.fresh?.closedGroups ?? [] }
        tracking.fallDetector = FallDetector(resort: loaded.first)
        tracking.fallStore = settingsStore
        tracking.onFall = { alert in FallNotifier.notify(alert) }
        tracking.onFallCleared = { FallNotifier.clear() }
        if ProcessInfo.processInfo.arguments.contains("-simulateFall") {   // UI-Test
            tracking.fallAlert = .init(time: .now, coordinate: GeoPoint(latitude: 46.9705, longitude: 10.2915), speedBefore: 13.4)
        }
        autoStart = AutoStartService(tracking: tracking, settings: power, zones: loaded.first.map(AutoStartRule.zones(for:)) ?? [])
        autoStart.lastDayStart = { [repository] in ((try? repository.allDays()) ?? []).first { $0.mode == .ski }?.startDate }
        autoStart.onOpenClip = { [weak self] id in self?.openedClip = self?.coach.entry(id) }
        autoStart.onRate = { [weak self] key, stars in
            if let stars { self?.ratings.rate(key, stars: stars) } else { self?.router.tab = .today }
        }
        autoStart.log = { [recordingLog] in recordingLog.add(.day, $0) }
        connectFriends()
    }

    // MARK: Bewerten nach der Abfahrt

    private func connectRatings(notifies: Bool) {
        let prompt = ratingPrompt, tracking = tracking!
        prompt.rated = { [ratings] in Set(ratings.book.ratings.keys) }
        if notifies {
            // Bei offener App stehen die Sterne schon auf der Tafel.
            prompt.notify = { [settings] piste in
                if !tracking.isUIVisible, settings.replayFileName == nil { RatingPromptService.send(piste) }
            }
            prompt.withdraw = { RatingPromptService.remove() }
        }
        tracking.onRunFinished = { [weak self] segments, points in
            guard let self, let resort = self.defaultResort else { return }
            let descent = tracking.liveMetrics.descent
            Task {
                await prompt.runFinished(segments, points: points, descent: descent, resort: resort)
                self.updateLockScreen()
            }
        }
        RatePisteIntent.onRate = { [ratings] key, stars in ratings.rate(key, stars: stars) }
    }

    /// Für die Anzeige am Sperrbildschirm: welche Piste gerade gefragt ist, mit deinen Sternen.
    private var lockScreenRating: SkiDayActivity.Rating? {
        guard let key = ratingPrompt.lockScreenKey, let piste = defaultResort?.piste(forGroup: key) else { return nil }
        let color: SkiDayActivity.PisteColor = switch piste.difficulty.mapColor {
        case Theme.pisteBlue: .blue
        case Theme.pisteRed: .red
        case Theme.pisteBlack: .black
        case Theme.pisteOrange: .orange
        default: .grey
        }
        return .init(piste: key, number: piste.ref ?? "–", color: color, stars: ratings.book.ratings[key]?.stars)
    }

    // MARK: Freunde

    private func connectFriends() {
        let crew = crew, tracking = tracking!, live = crewLive
        live.profile = { [weak self] in
            CrewProfile(name: crew.myName, color: crew.myColor, stats: crew.sharesStats ? self?.ownCrewStats : nil)
        }
        live.isRecording = { [settings] in tracking.isRecording && settings.replayFileName == nil }
        live.currentPosition = { [weak self] in self?.sharedPosition }
        live.onStateChanged = { [weak self] in self?.updateFriendWatching() }
        live.onFriendFall = { friend, time in FallNotifier.notify(friend: friend.name, time: time) }
        live.ownRatings = { [ratings, pisteTimes] in
            guard crew.sharesStats, !pisteTimes.times.isEmpty else { return ratings.shared }
            var book = ratings.shared ?? RatingBook()
            book.times = pisteTimes.times
            return book.shared(at: .now)
        }
        live.ownPhoto = { [profilePhoto] in crew.sharesPhoto ? profilePhoto.forFriends : nil }
        profilePhoto.onChanged = { live.profileChanged() }
        ratings.onChanged = { [weak self] in
            live.ratingsChanged()
            self?.ratingPrompt.ratingsChanged()
            self?.updateLockScreen()
        }
        // Mit dem Beispiel-Server geht nichts ins Netz
        if !ProcessInfo.processInfo.arguments.contains("-crewSample") { coach.connect(live) }
        live.onSynced = { [coach] waiting in if waiting > 0 { coach.exchangeClips() } }
        crew.hasFriends = { live.hasFriends }
        tracking.onHeartbeat = { [weak self] in
            live.tick()
            self?.recordingGuard.pulse()
            self?.heartbeat()
        }
        crew.onShownChanged = { [weak self] in self?.updateFriendWatching() }
        crew.onProfileChanged = { live.profileChanged() }
        crew.onStatsSharingChanged = { live.ratingsChanged() }
    }

    /// Alle paar Sekunden während der Aufzeichnung, auch in der Tasche: Sperrbildschirm, Navigation, Heimweg.
    private func heartbeat() {
        guard tracking.isRecording else { return }
        ratingPrompt.update(descent: tracking.liveMetrics.descent)
        updateLockScreen()
        guard let point = tracking.latestLocation?.coordinate else { return }
        // Bei sichtbarer Karte führt „Heute“ die Navigation mit jedem Punkt selbst.
        if !tracking.isUIVisible { navigation.update(location: point) }
        Task { await updateWayHome(location: point) }
    }

    private func updateLockScreen() {
        guard tracking.isRecording else { return }
        let activity: SkiDayActivity.Activity = switch tracking.powerState {
        case .moving: .run
        case .lift: .lift
        case .stationary: .pause
        }
        let speed = activity == .pause ? 0 : tracking.liveSpeed
        liveActivity.update(.init(speed: Int((speed * 3.6).rounded()), maxSpeed: Int((tracking.liveMaxSpeed * 3.6).rounded()), activity: activity,
                                  rating: activity == .run ? nil : lockScreenRating),
                            start: tracking.activeDay?.startDate ?? .now, canStart: tracking.isUIVisible)
    }

    /// Heimweg neu rechnen (der Dienst drosselt selbst). Auf der Liftfahrt gilt der Stand von der Talstation weiter:
    /// Umkehren kann man dort nicht, und unter dem Lift liegen fremde Pisten.
    func updateWayHome(location: GeoPoint?) async {
        guard let resort = defaultResort, !(tracking.isRecording && tracking.powerState == .lift) else { return }
        await wayHome.update(location: location, resort: resort, network: navigation.network, ability: navigation.ability,
                             status: status.status, hours: status.hours, recording: tracking.isRecording && settings.replayFileName == nil)
    }

    /// Führt ins Tal zur schnellsten Talstation im Ort (nie nur zur Mittelstation).
    func startWayHome(from point: GeoPoint) async -> Bool {
        guard let resort = defaultResort else { return false }
        let stations = WayHome.valleyStations(wayHome.base, resort).enumerated().map { i, p in
            ResortPlace(id: "home/\(i)", kind: .hut, name: wayHome.base.title, lat: p.latitude, lon: p.longitude)
        }
        guard let best = await navigation.nearest(of: stations, from: point, resort: resort) else { return false }
        navigation.start(best.route, goal: best.goal, at: point)
        return true
    }

    /// Ansicht mit Freunden auf/zu, App sichtbar/unsichtbar, erster Freund oder keiner mehr.
    func updateFriendWatching() {
        let watching = crew.isShown && tracking.isUIVisible
        crewLive.isWatching = watching
        // Ohne Aufzeichnung liefert der Kompass den eigenen Standort, aber nur, wenn er auch geteilt wird.
        let needsCompass = watching && crewLive.hasFriends && !crewLive.isHidden
        guard needsCompass != crewUsesCompass else { return }
        crewUsesCompass = needsCompass
        if needsCompass { compass.start() } else { compass.stop() }
    }

    /// Eigene Position für die Freunde. Nie aus einem Replay: Das wäre ein falscher Ort.
    private var sharedPosition: CrewPosition? {
        if tracking.isRecording, settings.replayFileName == nil, let fall = tracking.unansweredFall, let alert = tracking.fallAlert {
            // Im Liegen kommen kaum noch Punkte, oft nur grobe. Der Ort bleibt trotzdem sichtbar, solange niemand antwortet.
            return CrewPosition(time: .now, point: alert.place(latest: tracking.latestLocation), speed: 0, activity: .idle, fall: fall)
        }
        if tracking.isRecording, settings.replayFileName == nil, let r = tracking.latestLocation {
            // Im Stehen (Hütte) drosselt iOS das GPS; der letzte Ort stimmt dann weiter.
            let resting = tracking.powerState == .stationary
            guard r.horizontalAccuracy <= 200, Date.now.timeIntervalSince(r.timestamp) <= (resting ? 7200 : 120) else { return nil }
            let speed = resting ? 0 : r.speed ?? 0
            let activity: CrewPosition.Activity = tracking.powerState == .lift ? .lift : speed >= 1.5 ? .run : .idle
            return CrewPosition(time: resting ? .now : r.timestamp, point: r.coordinate, speed: speed, activity: activity,
                                fall: tracking.unansweredFall)
        }
        guard let p = compass.location, let updated = compass.updated, let accuracy = compass.accuracy,
              accuracy <= 200, Date.now.timeIntervalSince(updated) <= 120 else { return nil }
        let speed = compass.speed ?? 0
        return CrewPosition(time: updated, point: p, speed: speed, activity: speed >= 1.5 ? .run : .idle)
    }

    /// Einladungslink aus dem Browser (`skitracker://join#…`) oder ein Clip für die KI-Technikanalyse (`.skiclip`).
    func open(_ url: URL) {
        if url.isFileURL {
            guard url.pathExtension.lowercased() == ClipFile.fileExtension else { return }
            Task {
                do { openedClip = try await coach.open(url) } catch { clipError = Self.clipProblem(error) }
            }
            return
        }
        guard url.scheme == "skitracker", crewLive.open(url.absoluteString) else { return }
        router.tab = .profile
        router.profilePage = .friends
    }

    static func clipProblem(_ error: any Error) -> String {
        (error as? ClipFile.Broken)?.message ?? String(localized: "Die Datei lässt sich nicht öffnen.")
    }

    /// Im Test (UI-Tests, Vorschau) eigene, leere Einstellungen, damit nichts vom Gerät hineinspielt.
    private static func testDefaults() -> UserDefaults {
        let name = "skitracker.tests"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Beim App-Start (auch im Hintergrund nach einem Standort-Neustart durch iOS): laufenden Tag
    /// fortsetzen und den Auto-Start wieder einrichten.
    func launch() async {
        let launchedInBackground = UIApplication.shared.applicationState == .background
        recordingLog.add(.app, "App gestartet, Version \(AppVersion.display)\(launchedInBackground ? ", im Hintergrund durch iOS" : ""), Standort \(permissions.location.rawValue)\(permissions.preciseLocation ? "" : " (ungenau)")")
        if let days = power.power.plan().keepRawDays { rawData.removeIMU(olderThan: days) }
        await tracking.restoreIfNeeded()
        await autoStart.refresh()
        await signature.scheduleReminder()
        if !tracking.isRecording {   // Reste einer beendeten Sitzung
            liveActivity.end()
            recordingGuard.end()
        }
        if !tracking.isRecording {
            let refreshed = await repository.refreshOutdatedDays()
            if refreshed > 0 { recordingLog.add(.app, "\(refreshed) gespeicherte Tage mit der neuen Erkennung ausgewertet") }
        }
        await repository.prepareSegments(of: (try? repository.allDays()) ?? [])
        if crewLive.hasFriends { await refreshCrewStats() }
        // Navigationsnetz und Beispielfreund im Hintergrund vorbereiten (offline, ein paar ms).
        if let resort = defaultResort {
            let network = await navigation.prepare(resort: resort)
            await crew.prepareDemo(network: network, resort: resort)
        }
    }

    /// App kommt in den Vordergrund: bei „Fusion nur beim Laden“ fehlende Abfahrten nachrechnen.
    func appBecameActive() {
        storageWarning = StorageSpace.warning(available: StorageSpace.available())
        // „Heute“ bleibt offen liegen: Ohne das bliebe der Stand der Lifte der vom ersten Öffnen (höchstens alle 15 min).
        if router.tab == .today || navigation.isActive { Task { await status.refresh() } }
        coach.exchangeClips()   // hat jemand einen Clip geschickt oder wartet noch einer? Nur mit Freunden
        if !tracking.isRecording { Task { await updates.checkIfDue() } }   // am Berg kein Netz für so etwas
        guard power.power.plan().fusionEnabled, power.power.plan().fusion == .whileCharging else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let state = UIDevice.current.batteryState
        guard state == .charging || state == .full, !tracking.isRecording else { return }
        let days = Array(((try? repository.allDays()) ?? []).prefix(10))
        Task { await fusion.fusePendingWhileCharging(days: days) }
    }

    /// Höhenmodell eines Skigebiets (Mapterhorn-Kacheln im App-Paket), beim ersten Zugriff geladen.
    func terrain(resortID: String?) -> (any ElevationModel)? {
        guard let id = resortID ?? defaultResort?.id else { return nil }
        if id == defaultResort?.id, let shared = repository.analyzer.terrain { return shared }
        if let cached = terrainCache[id] { return cached }
        let model = TerrainTiles.bundled(resortID: id)
        terrainCache[id] = model
        return model
    }
    @ObservationIgnored private var terrainCache: [String: TerrainTiles?] = [:]

    /// Das Skigebiet für Karte und Statistik (vorerst nur Ischgl).
    var defaultResort: Resort? { resorts.first }

    func resort(id: String?) -> Resort? {
        id.flatMap { id in resorts.first { $0.id == id } }
    }

    /// Echte iPhone-Sensoren.
    /// `motion`: Stufe der Bewegungssensoren (Beschleunigung, Gyroskop). Bei der Aufzeichnung ist die
    /// Quelle immer dabei (bei „Aus“ angehalten), damit „Maximal für heute“ sofort wirkt.
    func makeLiveSources(configuration: LocationConfiguration = .balanced,
                         motion: SensorPlan.MotionLevel? = nil) -> [any SensorSource] {
        let gps = LiveLocationSource(configuration: configuration)
        gps.onProblem = { [weak self] text in
            if let self, self.tracking.isRecording { self.recordingLog.add(.gps, text) }
        }
        var sources: [any SensorSource] = [gps, LiveAltitudeSource(), LiveActivitySource()]
        if let motion { sources.append(LiveMotionSource(level: motion)) }
        return sources
    }

    /// Quellen für die Aufzeichnung laut Einstellung (live oder Replay zum Ausprobieren).
    func makeTrackingSources() async throws -> [any SensorSource] {
        guard let name = settings.replayFileName,
              let item = replayCatalog.items().first(where: { $0.url.lastPathComponent == name }) else {
            return makeLiveSources(configuration: PowerPolicy.configuration(for: .moving, settings: power.power),
                                   motion: power.power.plan().motion)
        }
        let log = try await ReplayParser.load(contentsOf: item.url)
        return [ReplaySensorSource(log: log, speed: settings.replaySpeed)]
    }

    /// Für UI-Tests: Start mit `-uiTesting YES` nutzt einen leeren Speicher im Arbeitsspeicher.
    static let live = AppEnvironment(
        inMemory: ProcessInfo.processInfo.arguments.contains("-uiTesting"))
    static let preview = AppEnvironment(inMemory: true)
}

/// Woher die Aufzeichnung ihre Daten bekommt. Standard: echte Sensoren.
/// Ein Replay ist nützlich im Simulator und um die App ohne Skitag auszuprobieren.
@Observable
final class TrackingSourceSettings {
    @ObservationIgnored private let defaults: UserDefaults
    static let replayKey = "trackingReplay"
    static let speedKey = "trackingReplaySpeed"
    static let recordRawKey = "recordRawData"
    static let walkingTestKey = "walkingTest"
    static let barometerSuspectKey = "barometerSuspect"
    static let usesBarometerKey = "usesBarometer"

    /// Dateiname eines Replays oder nil für Live-Sensoren.
    var replayFileName: String? {
        didSet { defaults.set(replayFileName, forKey: Self.replayKey) }
    }
    /// Abspieltempo; 0 bedeutet „sofort“.
    var replaySpeed: Double {
        didSet { defaults.set(replaySpeed, forKey: Self.speedKey) }
    }
    /// Rohdaten echter Aufzeichnungen als Replay mitschreiben (Standard an: wenige MB pro Tag,
    /// dafür lässt sich jeder echte Skitag im Simulator nachspielen und auswerten).
    var recordRawData: Bool {
        didSet { defaults.set(recordRawData, forKey: Self.recordRawKey) }
    }

    /// Testmodus Gehen: neue Aufzeichnungen nutzen Schwellwerte für Gehtempo (`TrackingMode`).
    var walkingTest: Bool {
        didSet { if !isolated { defaults.set(walkingTest, forKey: Self.walkingTestKey) } }
    }
    /// Das Barometer dieses iPhones hat zuletzt nicht reagiert; die nächste Aufnahme beginnt mit GPS-Höhe.
    var barometerSuspect: Bool {
        didSet { if !isolated { defaults.set(barometerSuspect, forKey: Self.barometerSuspectKey) } }
    }
    /// Barometer benutzen. Standard aus (Gregs Wunsch vom 24.12.2026): Höhe nur aus dem GPS, wie auf Handys ohne Barometer.
    var usesBarometer: Bool {
        didSet { if !isolated { defaults.set(usesBarometer, forKey: Self.usesBarometerKey) } }
    }
    @ObservationIgnored private let isolated: Bool

    /// `isolated` (UI-Tests): Testmodus Gehen nur per Startargument `-walkingTest YES`, nie vom Gerät übernommen
    /// (sonst erkennen die Replays nach einem Spaziergang andere Abschnitte).
    init(defaults: UserDefaults, isolated: Bool = false) {
        self.defaults = defaults
        self.isolated = isolated
        walkingTest = isolated
            ? ProcessInfo.processInfo.arguments.contains("-walkingTest") && defaults.bool(forKey: Self.walkingTestKey)
            : defaults.bool(forKey: Self.walkingTestKey)
        barometerSuspect = isolated ? false : defaults.bool(forKey: Self.barometerSuspectKey)
        usesBarometer = isolated ? true : defaults.bool(forKey: Self.usesBarometerKey)
        replayFileName = defaults.string(forKey: Self.replayKey).flatMap { $0.isEmpty ? nil : $0 }
        replaySpeed = defaults.object(forKey: Self.speedKey) != nil ? defaults.double(forKey: Self.speedKey) : 60
        recordRawData = defaults.object(forKey: Self.recordRawKey) as? Bool ?? true
    }
}

extension AppEnvironment {
    /// Wolken oder Nebel zu dieser Zeit; nil auch, wenn das Wetter laut Einstellung nicht mitzählt.
    func sunCover(at date: Date) -> SunCover? {
        sun.usesWeather ? SunService.cover(weather.weather, at: date, now: sun.now) : nil
    }

    /// Sonnige Pisten für Karte und Pistenplan; nil, wenn die Ebene aus ist oder Wolken die Sonne verdecken.
    var sunOverlay: SunSnapshot? {
        guard sun.isOn, let snapshot = sun.snapshot, sunCover(at: snapshot.date) == nil else { return nil }
        return snapshot
    }
}

/// Einstellungen der Karte.
@Observable
final class MapSettings {
    @ObservationIgnored private let defaults: UserDefaults
    static let onlineKey = "mapOnlineDetail"
    static let lockScreenKey = "lockScreenSpeed"
    static let hutsKey = "mapHuts"
    static let toiletsKey = "mapToilets"

    /// Hütten und Restaurants auf der Karte zeigen.
    var showsHuts: Bool {
        didSet { defaults.set(showsHuts, forKey: Self.hutsKey) }
    }
    /// WCs auf der Karte zeigen.
    var showsToilets: Bool {
        didSet { defaults.set(showsToilets, forKey: Self.toiletsKey) }
    }

    /// Tempo während der Aufzeichnung auf dem Sperrbildschirm zeigen.
    var lockScreen: Bool {
        didSet { defaults.set(lockScreen, forKey: Self.lockScreenKey) }
    }

    /// Außerhalb der Offline-Daten (Ischgl genau, Alpenraum grob, Welt sehr grob) Details aus dem
    /// Netz laden (OpenFreeMap). Standard an; am Berg und beim Tracking spielt es keine Rolle,
    /// dort ist alles offline. Roaming regelt iOS (Daten-Roaming aus = kein Abruf).
    var onlineDetail: Bool {
        didSet { defaults.set(onlineDetail, forKey: Self.onlineKey) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        onlineDetail = defaults.object(forKey: Self.onlineKey) as? Bool ?? true
        lockScreen = defaults.object(forKey: Self.lockScreenKey) as? Bool ?? true
        showsHuts = defaults.object(forKey: Self.hutsKey) as? Bool ?? true
        showsToilets = defaults.object(forKey: Self.toiletsKey) as? Bool ?? true
    }
}
