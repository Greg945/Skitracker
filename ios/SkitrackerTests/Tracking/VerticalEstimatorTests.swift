import Foundation
import simd
import Testing
@testable import Skitracker

/// Höhe mit Barometer-Prüfung (KORREKTUR2 1–2, Tests aus Abschnitt 5). Gregs Spaziergang liegt nicht im
/// Repo; die Fälle sind synthetisch nachgebaut (fester Zufall) oder nutzen die mitgelieferten Replays.
@MainActor
struct VerticalEstimatorTests {
    // MARK: Synthetischer Tag

    /// Fester Zufall (LCG + Box-Muller), damit die Tests reproduzierbar sind.
    struct Noise {
        var state: UInt64
        mutating func uniform() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        mutating func gauss() -> Double {
            let u = max(uniform(), 1e-12), v = uniform()
            return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
        }
    }

    enum Baro {
        case blocked
        case healthy(driftPerHour: Double)
        /// hängt im Zeitraum (s) und misst danach wieder Änderungen
        case stuck(ClosedRange<Double>)
    }

    static let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// Lift 600 s (+300 m), Abfahrt 400 s (−300 m), wiederholt.
    nonisolated static func skiProfile(_ t: Double) -> Double {
        let c = t.truncatingRemainder(dividingBy: 1000)
        return c < 600 ? 2000 + 300 * c / 600 : 2300 - 300 * (c - 600) / 400
    }

    struct Day {
        var events: [SensorEvent] = []
        var ascent = 0.0, descent = 0.0
    }

    /// Ereignisse mit 1 Hz: Barometer, GPS (vAcc, σ), optional Apples absolute Höhe mit zwei Neukalibrierungen.
    static func day(duration: Double = 4000, baro: Baro, recalibrations: Bool = false, vAcc: Double = 5,
                    gpsNoise: Double = 4, seed: UInt64 = 1) -> Day {
        var noise = Noise(state: seed)
        var d = Day()
        var stuckAt: Double?
        for i in 0...Int(duration) {
            let t = Double(i), h = skiProfile(t)
            if i > 0 {
                let dh = h - skiProfile(t - 1)
                if dh > 0 { d.ascent += dh } else { d.descent -= dh }
            }
            let rel: Double
            switch baro {
            case .blocked: rel = 0.3 * noise.gauss()
            case .healthy(let drift): rel = h - skiProfile(0) + drift * t / 3600 + 0.15 * noise.gauss()
            case .stuck(let range):
                if range.contains(t) {
                    if stuckAt == nil { stuckAt = h - skiProfile(0) }
                    rel = stuckAt! + 0.15 * noise.gauss()
                } else if t > range.upperBound {
                    rel = stuckAt! + h - skiProfile(range.upperBound) + 0.15 * noise.gauss()
                } else {
                    rel = h - skiProfile(0) + 0.15 * noise.gauss()
                }
            }
            d.events.append(.altitude(AltitudeReading(timestamp: t0 + t, relativeAltitude: rel, pressure: nil)))
            if recalibrations {
                // Apple kalibriert neu: +4 m bei 900 s, −4 m bei 2700 s, nie zurück
                let jump = (t > 900 ? 4.0 : 0) + (t > 2700 ? -4.0 : 0)
                d.events.append(.absoluteAltitude(AbsoluteAltitudeReading(
                    timestamp: t0 + t + 0.2, altitude: skiProfile(0) + rel + jump, accuracy: 6, precision: 0.5)))
            }
            let p = GeoPoint(latitude: 47 + t * 3e-5, longitude: 10.3)
            d.events.append(.location(LocationReading(timestamp: t0 + t + 0.5, coordinate: p, altitude: h + gpsNoise * noise.gauss(),
                                                      horizontalAccuracy: 5, verticalAccuracy: vAcc, speed: 5, speedAccuracy: 0.5)))
        }
        return d
    }

    struct Run {
        var engine: TrackingEngine
        /// (Zeit s, neuer Modus, Höhe vor und nach dem Ereignis)
        var switches: [(t: Double, mode: AltitudeSource, before: Double, after: Double)] = []
        var points: [TrackPoint] = []
    }

    /// `switches`: Moduswechsel ab 5 s nach dem ersten Ereignis (davor kommt oft GPS vor dem ersten Barometer).
    static func run(_ events: [SensorEvent], suspect: Bool = false, usesBarometer: Bool = true) -> Run {
        var tuning = TrackingTuning.standard
        tuning.vertical.usesBarometer = usesBarometer
        tuning.vertical.barometerSuspect = suspect
        var r = Run(engine: TrackingEngine(tuning: tuning))
        var mode: AltitudeSource?
        let start = events.first?.timestamp ?? t0
        for e in events {
            let before = r.engine.metrics.currentAltitude
            r.engine.process(e)
            let now = r.engine.metrics.altitudeSource
            if let now, let old = mode, now != old, let before, let after = r.engine.metrics.currentAltitude,
               e.timestamp.timeIntervalSince(start) > 5 {
                r.switches.append((e.timestamp.timeIntervalSince(start), now, before, after))
            }
            mode = now
        }
        r.points = r.engine.drainPoints()
        return r
    }

    static func relativeError(_ a: Double, _ b: Double) -> Double { abs(a - b) / b }

    // MARK: Gedächtnis: Barometer reagierte zuletzt nicht

    /// Nach einem Ausfall beginnt die nächste Aufnahme mit GPS-Höhe: kein Wechsel mehr, Höhenmeter von Anfang an.
    @Test func suspectBarometerStartsWithGPS() {
        let day = Self.day(baro: .blocked)
        let first = Self.run(day.events)
        #expect(first.engine.verticalEstimator.barometerWorks(tuning: .standard) == false)
        let next = Self.run(day.events, suspect: true)
        #expect(next.switches.isEmpty)
        #expect(next.points.allSatisfy { $0.altitudeSource == .gps })
        #expect(next.engine.verticalEstimator.barometerWorks(tuning: .standard) == false)
        let (a, b) = (next.engine.metrics.ascent, first.engine.metrics.ascent)
        print("verdächtig: Hm", a, "statt", b, "Wahrheit", day.ascent)
        #expect(Self.relativeError(a, day.ascent) < 0.1)
        #expect(Self.relativeError(a, day.ascent) < Self.relativeError(b, day.ascent))
    }

    /// Misst das Barometer wieder, kommt es im ersten Lift zurück und gilt danach als gesund.
    @Test func recoveredBarometerIsUsedAgain() {
        let day = Self.day(baro: .healthy(driftPerHour: 2))
        let r = Self.run(day.events, suspect: true)
        #expect(r.switches.count == 1)
        #expect(r.switches.first?.mode == .barometer)
        #expect((r.switches.first?.t ?? .infinity) <= 180)
        #expect(r.engine.verticalEstimator.barometerWorks(tuning: .standard) == true)
        #expect(Self.relativeError(r.engine.metrics.ascent, day.ascent) < 0.05)
    }

    /// Ohne Höhenänderung kein Urteil: das gemerkte bleibt stehen.
    @Test func noVerdictWithoutElevation() {
        var e = VerticalEstimator()
        for i in 0..<600 {
            let t = Self.t0 + Double(i)
            e.addBarometer(0, at: t, tuning: .standard)
            e.addGPS(altitude: 500, verticalAccuracy: 4, speed: 1.5, at: t, tuning: .standard)
        }
        #expect(e.barometerWorks(tuning: .standard) == nil)
    }

    // MARK: Schalter „Barometer benutzen“

    /// Ausgeschaltet zählt nur das GPS, auch wenn das Barometer und Apples absolute Höhe gute Werte liefern:
    /// dieselben Höhenmeter wie ganz ohne Barometer.
    @Test func switchedOffBarometerIsNeverUsed() {
        let day = Self.day(baro: .healthy(driftPerHour: 2), recalibrations: true)
        let off = Self.run(day.events, usesBarometer: false)
        #expect(off.switches.isEmpty)
        #expect(off.points.allSatisfy { $0.altitudeSource == .gps })
        #expect(!off.engine.verticalEstimator.hasBarometer)
        #expect(off.engine.verticalEstimator.barometerWorks(tuning: .standard) == nil)
        #expect(Self.relativeError(off.engine.metrics.ascent, day.ascent) < 0.1)
        let gpsOnly = Self.run(day.events.filter { if case .location = $0 { true } else { false } })
        #expect(abs(off.engine.metrics.ascent - gpsOnly.engine.metrics.ascent) < 5)
    }

    /// Umschalten mitten im Skitag: Die Höhe springt nicht, und danach gilt sofort die neue Quelle.
    @Test func switchingDuringTheDayDoesNotJump() {
        let day = Self.day(baro: .healthy(driftPerHour: 2))
        var engine = TrackingEngine()
        var before: Double?, sources: [Int: AltitudeSource] = [:]
        for e in day.events {
            let t = Int(e.timestamp.timeIntervalSince(Self.t0))
            engine.tuning.vertical.usesBarometer = !(1200..<2400).contains(t)
            engine.process(e)
            let now = engine.metrics.currentAltitude ?? 0
            if let before, before > 0, [1200, 2400].contains(t) { #expect(abs(now - before) < 6) }
            before = now
            sources[t] = engine.metrics.altitudeSource
        }
        #expect(sources[1100] == .barometer)
        #expect(sources[1200] == .gps && sources[2399] == .gps)
        #expect(sources[2401] == .barometer && sources[4000] == .barometer)
        #expect(Self.relativeError(engine.metrics.ascent, day.ascent) < 0.1)
    }

    /// Tagesreplays mit ausgeschaltetem Barometer: Abfahrten und Lifte stimmen, Höhenmeter ± 20 %. Der schwierige Tag
    /// hat ein Funkloch im Lift: Die stehende GPS-Höhe darf ihn nicht in zwei Lifte teilen.
    @Test(arguments: ["ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay", "ischgl_real_day.skireplay"])
    func replaysWithSwitchedOffBarometer(file: String) async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let expected = try #require(log.header.expected)
        let r = Self.run(log.entries.map(\.event), usesBarometer: false)
        let result = DayAnalyzer().analyze(r.points)
        let summary = DaySummary(segments: result.segments)
        #expect(summary.runs.count == expected.runs)
        #expect(summary.lifts.count == expected.lifts)
        let corrected = try #require(result.correctedElevation)
        #expect(Self.relativeError(corrected.descent, expected.descent) < 0.2)
    }

    // MARK: 1. Barometer blockiert

    @Test func blockedBarometerSwitchesToGPSAndCountsElevation() {
        let day = Self.day(baro: .blocked)
        let r = Self.run(day.events)
        let first = try? #require(r.switches.first)
        #expect(first?.mode == .gps)
        // 8 m Höhenänderung nach 16 s im Lift (0,5 m/s): Wechsel spätestens 120 s danach
        #expect((first?.t ?? .infinity) <= 16 + 120, "Wechsel bei \(first?.t ?? -1) s")
        #expect(r.engine.metrics.altitudeSource == .gps)
        #expect((r.engine.metrics.barometerSlope ?? 1) < 0.2)
        let m = r.engine.metrics
        print("blockiert: Hm", m.ascent, m.descent, "Wahrheit", day.ascent, day.descent, "Wechsel", r.switches.map(\.t))
        #expect(Self.relativeError(m.ascent, day.ascent) < 0.2)
        #expect(Self.relativeError(m.descent, day.descent) < 0.2)
        // Abfahrten und Lifte werden erkannt
        let summary = DaySummary(segments: DayAnalyzer().analyze(r.points).segments)
        #expect(summary.lifts.count == 4)
        #expect(summary.runs.count == 4)
    }

    /// Mitgelieferte Tagesreplays mit konstantem Barometer (±0,3 m Rauschen): gleiche Abfahrten und Lifte wie
    /// mit gesundem Barometer, Höhenmeter innerhalb von 20 %.
    @Test(arguments: ["ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay", "ischgl_real_day.skireplay"])
    func replayWithBlockedBarometer(file: String) async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let expected = try #require(log.header.expected)
        var noise = Noise(state: 7)
        let events = log.entries.map { e -> SensorEvent in
            guard case .altitude(var a) = e.event else { return e.event }
            a.relativeAltitude = 0.3 * noise.gauss()
            return .altitude(a)
        }
        let r = Self.run(events)
        let m = r.engine.metrics
        let result = DayAnalyzer().analyze(r.points)
        let summary = DaySummary(segments: result.segments)
        print(file, "blockiert: Hm", m.ascent, m.descent, "soll", expected.ascent, expected.descent,
              "nachträglich", result.correctedElevation.map { "\($0)" } ?? "-", "Wechsel", r.switches.map(\.t))
        #expect(r.engine.metrics.altitudeSource == .gps)
        #expect(summary.runs.count == expected.runs)
        #expect(summary.lifts.count == expected.lifts)
        // Live ohne die wandernde GPS-Höhe in Pausen (vorher bis +21 %)
        #expect(Self.relativeError(m.ascent, expected.ascent) < 0.1)
        #expect(Self.relativeError(m.descent, expected.descent) < 0.1)
        let corrected = try #require(result.correctedElevation, "GPS-Strecken werden nachträglich geglättet")
        #expect(Self.relativeError(corrected.descent, expected.descent) < 0.2)
        #expect(Self.relativeError(corrected.ascent, expected.ascent) < 0.2)
        #expect(result.altitudeSpans.count == 1)
    }

    // MARK: 2. Gesund mit Wetterdrift

    @Test func healthyBarometerWithWeatherDriftStaysInBarometerMode() {
        let day = Self.day(baro: .healthy(driftPerHour: 8), vAcc: 5, gpsNoise: 5)
        let r = Self.run(day.events)
        #expect(r.switches.isEmpty, "Wechsel bei \(r.switches.map(\.t))")
        let m = r.engine.metrics
        print("gesund: Hm", m.ascent, m.descent, "k", m.barometerSlope ?? -1)
        #expect(m.altitudeSource == .barometer)
        #expect(abs((m.barometerSlope ?? 0) - 1) < 0.15)
        #expect(Self.relativeError(m.ascent, day.ascent) < 0.05)
        #expect(Self.relativeError(m.descent, day.descent) < 0.05)
        #expect(DayAnalyzer().analyze(r.points).altitudeSpans.isEmpty)
    }

    @Test(arguments: ["ischgl_synthetic_day.skireplay", "ischgl_hard_day.skireplay", "ischgl_real_day.skireplay"])
    func bundledReplaysKeepTheBarometer(file: String) async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == file })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let r = Self.run(log.entries.map(\.event))
        #expect(r.switches.isEmpty, "\(file): Wechsel bei \(r.switches.map(\.t))")
        let result = DayAnalyzer().analyze(r.points)
        #expect(result.correctedElevation == nil)
        #expect(result.altitudeSpans.isEmpty)
    }

    // MARK: 3. Barometer hängt zeitweise

    @Test(arguments: [1, 2, 3] as [UInt64])
    func stuckBarometerSwitchesToGPSAndBackWithoutJump(seed: UInt64) {
        let day = Self.day(baro: .stuck(600...1200), seed: seed)
        let r = Self.run(day.events)
        print("hängt:", r.switches.map { ($0.t, $0.mode, $0.after - $0.before) })
        let toGPS = r.switches.first { $0.mode == .gps }
        let back = r.switches.first { $0.mode == .barometer && $0.t > (toGPS?.t ?? 0) }
        #expect(toGPS.map { $0.t > 600 && $0.t < 720 } ?? false, "Wechsel auf GPS bei \(toGPS?.t ?? -1) s")
        #expect(back.map { $0.t > 1200 && $0.t < 1500 } ?? false, "zurück bei \(back?.t ?? -1) s")
        for s in r.switches { #expect(abs(s.after - s.before) < 1, "Sprung \(s.after - s.before) m bei \(s.t) s") }
        #expect(r.engine.metrics.altitudeSource == .barometer)
        #expect(Self.relativeError(r.engine.metrics.ascent, day.ascent) < 0.1)
    }

    // MARK: 4. Apple-Neukalibrierung

    @Test func appleRecalibrationAddsNoElevation() {
        let plain = Self.run(Self.day(baro: .healthy(driftPerHour: 0)).events).engine.metrics
        let jumps = Self.run(Self.day(baro: .healthy(driftPerHour: 0), recalibrations: true).events).engine.metrics
        #expect(abs(jumps.ascent - plain.ascent) < 0.5)
        #expect(abs(jumps.descent - plain.descent) < 0.5)
        #expect(abs((jumps.currentAltitude ?? 0) - (plain.currentAltitude ?? 0)) < 0.5)
    }

    // MARK: 6. Lift mit blockiertem Barometer

    /// Profil „Technik“: Nach dem Wechsel auf GPS erkennt die PowerPolicy Lifte aus der GPS-Höhe und startet
    /// die Bewegungssensoren an der Bergstation, wegen der längeren Fenster spätestens 20 s nach Beginn der
    /// Abfahrt (statt 4 s mit Barometer).
    @Test func liftIsDetectedWithBlockedBarometer() async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        var settings = PowerSettings()
        settings.profile = .technique
        var policy = PowerPolicy(settings: settings)
        var noise = Noise(state: 7)
        var states: [(t: TimeInterval, state: PowerPolicy.State)] = [], motion: [(t: TimeInterval, on: Bool)] = []
        var switchedAt: TimeInterval?
        for e in log.entries {
            var event = e.event
            if case .altitude(var a) = event { a.relativeAltitude = 0.3 * noise.gauss(); event = .altitude(a) }
            _ = policy.process(event)
            if switchedAt == nil, policy.gpsMode { switchedAt = e.offset }
            if states.last?.state != policy.state { states.append((e.offset, policy.state)) }
            if motion.last?.on != policy.motionActive { motion.append((e.offset, policy.motionActive)) }
        }
        let switched = try #require(switchedAt)
        func state(at t: TimeInterval) -> PowerPolicy.State? { states.last { $0.t <= t }?.state }
        func on(at t: TimeInterval) -> Bool { motion.last { $0.t <= t }?.on ?? false }
        let truth = log.truth
        var checked = 0
        for i in truth.indices.dropLast() where truth[i].kind == .lift && truth[i + 1].kind == .run
            && truth[i].offset > switched + 60 {
            let lift = truth[i].offset...truth[i + 1].offset
            let inner = stride(from: lift.lowerBound + 90, to: lift.upperBound - 20, by: 5).map { $0 }
            #expect(Double(inner.count { state(at: $0) == .lift }) / Double(max(inner.count, 1)) > 0.6,
                    "Lift bei \(Int(lift.lowerBound)) s nicht erkannt")
            #expect(on(at: lift.upperBound + 20), "Sensoren bei Abfahrt \(Int(lift.upperBound)) s nicht an")
            checked += 1
        }
        #expect(checked >= 3)
    }

    // MARK: Bausteine

    @Test func gpsFilterRejectsOutliers() {
        var v = VerticalEstimator()
        for s in 0..<60 {
            let z = 1500 + (s == 30 ? 80.0 : 0)
            v.addGPS(altitude: z, verticalAccuracy: 4, speed: 3, at: Self.t0 + Double(s), tuning: .standard)
        }
        #expect(abs((v.gpsHeight ?? 0) - 1500) < 0.5)
        #expect(v.mode == .gps)
    }

    @Test func gpsWithPoorVerticalAccuracyIsNotUsed() {
        var v = VerticalEstimator()
        v.addGPS(altitude: 1500, verticalAccuracy: 4, speed: 3, at: Self.t0, tuning: .standard)
        v.addGPS(altitude: 1600, verticalAccuracy: 20, speed: 3, at: Self.t0 + 1, tuning: .standard)
        #expect(v.gpsHeight == 1500)
    }

    @Test func checkNeedsEnoughSwingAndSignal() {
        let tuning = VerticalTuning.standard
        let times = (0..<100).map(Double.init)
        let flat = times.map { _ in 1500.0 }
        #expect(BaroCheck.evaluate(times: times, reference: times.map { 1500 + $0 * 0.05 }, barometer: flat, tuning: tuning) == nil,
                "5 m Schwankung reichen nicht")
        let climb = times.map { 1500 + $0 * 0.2 }
        let blocked = try? #require(BaroCheck.evaluate(times: times, reference: climb, barometer: flat, tuning: tuning))
        #expect(blocked?.isImplausible(tuning) == true)
        let healthy = try? #require(BaroCheck.evaluate(times: times, reference: climb, barometer: times.map { $0 * 0.2 }, tuning: tuning))
        #expect(healthy?.isPlausible(tuning) == true)
        #expect(abs((healthy?.slope ?? 0) - 1) < 1e-9)
        // Schwankung, die vor allem Rauschen ist, wird nicht geprüft
        #expect(BaroCheck.evaluate(times: times, reference: climb, barometer: flat, tuning: tuning, referenceNoise: 10) == nil)
    }

    @Test func standstillDoesNotCountAsBlockedBarometer() {
        var v = VerticalEstimator()
        var noise = Noise(state: 3)
        // 20 min Pause: Barometer ruhig, GPS-Höhe wandert langsam um ±8 m
        for s in 0..<1200 {
            let t = Self.t0 + Double(s)
            v.addBarometer(0.1 * noise.gauss(), at: t, tuning: .standard)
            v.addGPS(altitude: 1500 + 8 * sin(Double(s) / 120) + 2 * noise.gauss(), verticalAccuracy: 4, speed: 0.1,
                     at: t + 0.5, tuning: .standard)
        }
        #expect(v.mode == .barometer)
    }

    @Test func estimatorStateRoundTripsThroughJSON() throws {
        let r = Self.run(Array(Self.day(duration: 300, baro: .blocked).events))
        let v = r.engine.verticalEstimator
        let back = try JSONDecoder().decode(VerticalEstimator.self, from: JSONEncoder().encode(v))
        #expect(back == v)
    }

    /// Gespeicherter Engine-Zustand von Version 3.0 (mit `AltitudeFusion` unter „fusion“) bleibt lesbar.
    @Test func engineStateWithOldAltitudeFusionDecodes() throws {
        var engine = TrackingEngine()
        for e in Self.day(duration: 30, baro: .healthy(driftPerHour: 0)).events { engine.process(e) }
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(engine)) as? [String: Any])
        json.removeValue(forKey: "vertical")
        json.removeValue(forKey: "elevationModeChanges")
        json["fusion"] = ["offset": 1500.0, "lastBarometer": 0.0, "hasBarometer": true]
        var decoded = try JSONDecoder().decode(TrackingEngine.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.metrics.ascent == engine.metrics.ascent)
        decoded.process(.altitude(AltitudeReading(timestamp: Self.t0 + 40, relativeAltitude: 1, pressure: nil)))
        #expect(decoded.metrics.altitudeSource == .barometer)
    }

    // MARK: Nachträglich

    @Test func reanalysisReplacesBlockedBarometerBeforeTheLiveSwitch() {
        let day = Self.day(duration: 1000, baro: .blocked)
        let r = Self.run(day.events)
        let switchTime = try? #require(r.switches.first?.t)
        let result = VerticalReanalysis.analyze(r.points)
        #expect(result.corrected)
        // Vor dem Wechsel stand die Höhe still; nachträglich folgt sie dem Gelände
        let early = result.points.filter { $0.timestamp.timeIntervalSince(Self.t0) < (switchTime ?? 0) - 10 }
        #expect(!early.isEmpty)
        let err = early.map { abs($0.altitude - Self.skiProfile($0.timestamp.timeIntervalSince(Self.t0))) }
        #expect((err.max() ?? 99) < 12, "max \(err.max() ?? -1) m")
        #expect(result.points.allSatisfy { $0.altitudeSource == .gps })
        let span = try? #require(result.spans.first)
        #expect(result.spans.count == 1)
        #expect(abs(span?.slope ?? 1) < 0.2)
        #expect(span?.noBarometer == false)
        // idempotent
        let again = VerticalReanalysis.analyze(result.points)
        #expect(!again.corrected)
        #expect(again.points == result.points)
        // keine Stufe am Rand
        let steps = zip(result.points, result.points.dropFirst()).map { abs($1.altitude - $0.altitude) }
        #expect((steps.max() ?? 0) < 8)
    }

    /// Gelände unter `skiProfile`: Die Länge steht für die Zeit. Im Lift hängt man 40 m darüber.
    struct ProfileTerrain: ElevationModel {
        var error = 0.0
        func elevation(latitude: Double, longitude: Double) -> Double? {
            let t = ((longitude - 10) * 1e5).rounded()
            let onLift = t.truncatingRemainder(dividingBy: 1000) < 600
            return VerticalEstimatorTests.skiProfile(t) - 1 - (onLift ? 40 : 0) + error
        }
    }

    /// GPS-Höhe mit festem Fehler von 12 m und Rauschen, ohne Barometer.
    static func gpsDay(bias: Double) -> [TrackPoint] {
        var noise = Noise(state: 5)
        return (0...4000).map { i in
            let t = Double(i), h = skiProfile(t) + bias + 3 * noise.gauss()
            var p = TrackPoint(timestamp: t0 + t, coordinate: GeoPoint(latitude: 47, longitude: 10 + t * 1e-5), altitude: h,
                               speed: 8, horizontalAccuracy: 5)
            p.altitudeSource = .gps; p.gpsAltitude = h; p.gpsVerticalAccuracy = 6
            return p
        }
    }

    @Test func terrainRemovesTheGPSAltitudeError() {
        func error(_ r: VerticalReanalysis.Result) -> Double {
            let e = r.points.map { $0.altitude - Self.skiProfile($0.timestamp.timeIntervalSince(Self.t0)) }
            return (e.reduce(0) { $0 + $1 * $1 } / Double(e.count)).squareRoot()
        }
        let day = Self.gpsDay(bias: 12)
        #expect(error(VerticalReanalysis.analyze(day)) > 11)
        let result = VerticalReanalysis.analyze(day, terrain: ProfileTerrain())
        #expect(error(result) < 3)
        #expect(!VerticalReanalysis.analyze(result.points, terrain: ProfileTerrain()).corrected)
    }

    private struct GroundBelow: ElevationModel {
        func elevation(latitude: Double, longitude: Double) -> Double? {
            VerticalEstimatorTests.skiProfile(((longitude - 10) * 1e5).rounded()) - 1
        }
    }

    /// Unbrauchbare GPS-Höhe (gemeldet 52 m, wandert um ±60 m): Dann zählt fast nur das Gelände unter dem Ort.
    @Test func terrainReplacesAnUnusableGPSAltitude() {
        var day = Self.gpsDay(bias: 0)
        for i in day.indices {
            let h = day[i].altitude + 60 * sin(Double(i) / 50)
            day[i].altitude = h; day[i].gpsAltitude = h
            day[i].gpsVerticalAccuracy = 52; day[i].horizontalAccuracy = 40
        }
        let result = VerticalReanalysis.analyze(day, terrain: GroundBelow())
        let errors = result.points.map { abs($0.altitude - Self.skiProfile($0.timestamp.timeIntervalSince(Self.t0))) }
        #expect(errors.reduce(0, +) / Double(errors.count) < 8)
    }

    @Test func terrainThatDoesNotFitIsIgnored() {
        let day = Self.gpsDay(bias: 0)
        #expect(VerticalReanalysis.analyze(day, terrain: ProfileTerrain(error: 60)).points == VerticalReanalysis.analyze(day).points)
    }

    /// Die Höhenmeter eines Tages mit GPS-Höhe kommen aus der geglätteten Höhe, nicht aus dem Zählwerk der Aufnahme.
    @Test func finishedGPSDayUsesTheSmoothedClimb() throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let day = try repo.startDay(at: Self.t0)
        try repo.finish(day, engine: TrackingEngine(), remaining: Self.gpsDay(bias: 0))
        #expect(Self.relativeError(day.descent, 1200) < 0.05)
        #expect(Self.relativeError(day.ascent, 1200) < 0.05)
    }

    /// Eine Stunde Hütte mit wandernder GPS-Höhe bringt keine Höhenmeter, und je ungenauer das GPS, desto höher die Schwelle.
    @Test func wanderingAltitudeInTheHutDoesNotCount() {
        func point(_ t: Double, _ h: Double, _ speed: Double) -> TrackPoint {
            var p = TrackPoint(timestamp: Self.t0 + t, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: h, speed: speed, horizontalAccuracy: 20)
            p.altitudeSource = .gps; p.gpsAltitude = h; p.gpsVerticalAccuracy = 20
            return p
        }
        let down = (0...100).map { point(Double($0), 2700 - 3 * Double($0), 12) }
        let hut = (1...720).map { point(100 + 5 * Double($0), 2400 + 15 * sin(Double($0) / 20), 0.2) }
        let again = (1...100).map { point(3700 + Double($0), 2400 - 3 * Double($0), 12) }
        let descent = DayAnalyzer.elevation(of: down + hut + again, tuning: .standard).descent
        #expect(abs(descent - 600) < 15)
        #expect(VerticalTuning.standard.gpsHysteresis(accuracy: 5) == 4)
        #expect(VerticalTuning.standard.gpsHysteresis(accuracy: nil) == 4)
        #expect(abs(VerticalTuning.standard.gpsHysteresis(accuracy: 30) - 18) < 1e-9)
    }

    @Test func oldPointsWithoutGPSAltitudeStayUnchanged() {
        let points = (0..<200).map { i in
            TrackPoint(timestamp: Self.t0 + Double(i), coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000,
                       speed: 5, horizontalAccuracy: 5)
        }
        let result = VerticalReanalysis.analyze(points)
        #expect(!result.corrected)
        #expect(result.spans.isEmpty)
        #expect(result.points == points)
    }

    // MARK: Format

    @Test func codecStoresAltitudeSourceAndGPSAltitude() {
        var a = TrackPoint(timestamp: Self.t0, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000, speed: 5,
                           horizontalAccuracy: 4, altitudeSource: .gps, gpsAltitude: 2003.5, gpsVerticalAccuracy: 4.5)
        let b = TrackPoint(timestamp: Self.t0 + 1, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2001, speed: 5,
                           horizontalAccuracy: 4, altitudeSource: .barometer)
        let plain = TrackPointCodec.encode([a, b])
        #expect(plain.first == TrackPointCodec.version)
        #expect(plain.count == 1 + 2 * TrackPointCodec.bytesPerPoint)
        let back = TrackPointCodec.decode(plain)
        #expect(back[0].altitudeSource == .gps && back[1].altitudeSource == .barometer)
        #expect(abs((back[0].gpsAltitude ?? 0) - 2003.5) < 1e-3 && abs((back[0].gpsVerticalAccuracy ?? 0) - 4.5) < 1e-4)
        #expect(back[1].gpsAltitude == nil && back[1].gpsVerticalAccuracy == nil)
        a.motion = PointMotion(yawRate: 0.5, turnSwitches: 1, maxG: 1.3, airtime: 0)
        let withMotion = TrackPointCodec.encode([a])
        #expect(withMotion.first == TrackPointCodec.motionVersion)
        #expect(withMotion.count == 1 + TrackPointCodec.bytesPerMotionPoint)
        let m = TrackPointCodec.decode(withMotion)[0]
        #expect(m.altitudeSource == .gps && m.motion?.turnSwitches == 1)
    }

    @Test func codecReadsVersion1() {
        var v1 = Data([1])
        func put<T: BitwiseCopyable>(_ x: T) { withUnsafeBytes(of: x) { v1.append(contentsOf: $0) } }
        put(Self.t0.timeIntervalSinceReferenceDate); put(47.0); put(10.3)
        put(Float(2000)); put(Float(12)); put(Float(4))
        let p = TrackPointCodec.decode(v1)
        #expect(p.count == 1)
        #expect(p.first?.altitude == 2000 && p.first?.altitudeSource == nil && p.first?.gpsAltitude == nil)
    }

    // MARK: 5. Fusion

    /// Gelände der Demo-Abfahrt aus der Wahrheit (nächste Pose), 1 m unter dem iPhone.
    struct TruthTerrain: ElevationModel {
        var poses: [(lat: Double, lon: Double, alt: Double)]
        func elevation(latitude: Double, longitude: Double) -> Double? {
            let k = cos(latitude * .pi / 180)
            let best = poses.min {
                pow($0.lat - latitude, 2) + pow(($0.lon - longitude) * k, 2) < pow($1.lat - latitude, 2) + pow(($1.lon - longitude) * k, 2)
            }
            return best.map { $0.alt - 1 }
        }
    }

    static func heightErrors(_ run: FusedRun, demo: FusionTests.Demo, input: FusionInput) -> (rms: Double, max: Double) {
        let offset = input.startDate.timeIntervalSince(demo.start)
        let e = run.samples.compactMap { s -> Double? in
            let t = s.t + offset
            guard t >= 25, t <= 140 else { return nil }
            let tr = demo.truth(at: t)
            return s.up - run.frame.enu(latitude: tr.lat, longitude: tr.lon, altitude: tr.alt).u
        }
        return ((e.reduce(0) { $0 + $1 * $1 } / Double(max(e.count, 1))).squareRoot(), e.map(abs).max() ?? .infinity)
    }

    @Test func fusionIgnoresBlockedBarometer() async throws {
        var demo = try await FusionTests.loadDemo()
        let healthy = try #require(demo.input())
        let a = try #require(FusionEngine.fuse(healthy))
        #expect((a.quality.baroUsable ?? 0) > 0.9)
        demo.altitudes = demo.altitudes.enumerated().map { var r = $0.element; r.relativeAltitude = 0.1 * sin(Double($0.offset)); return r }
        let input = try #require(demo.input())
        let run = try #require(FusionEngine.fuse(input))
        #expect((run.quality.baroUsable ?? 1) < 0.1)
        let e = Self.heightErrors(run, demo: demo, input: input)
        print("blockiert, Höhe:", e)
        #expect(e.max < 8, "Höhe weicht bis \(e.max) m ab")
        // horizontal unverändert gut
        FusionTests.expectTargets(FusionTests.errors(run, demo: demo, input: input), "Barometer blockiert")
    }

    @Test func groundModelSupportsHeightOnTheRun() async throws {
        var demo = try await FusionTests.loadDemo()
        demo.altitudes = demo.altitudes.enumerated().map { var r = $0.element; r.relativeAltitude = 0.1 * sin(Double($0.offset)); return r }
        let terrain = TruthTerrain(poses: stride(from: 0, to: demo.poses.count, by: 5).map { (demo.poses[$0].lat, demo.poses[$0].lon, demo.poses[$0].alt) })
        let without = try #require(demo.input())
        let plain = try #require(FusionEngine.fuse(without))
        let input = try #require(FusionInput.make(locations: demo.locations, altitudes: demo.altitudes, batches: demo.batches,
                                                  from: demo.start + 20, to: demo.start + 140, terrain: terrain))
        #expect(!input.ground.isEmpty)
        // nur auf der Abfahrt selbst, nicht im Rand davor (dort könnte man noch im Lift sitzen)
        let runStart = (demo.start + 20).timeIntervalSince(input.startDate)
        #expect(input.ground.allSatisfy { $0.t >= runStart - 1e-6 })
        let run = try #require(FusionEngine.fuse(input))
        #expect((run.quality.groundUpdates ?? 0) > 50)
        let e0 = Self.heightErrors(plain, demo: demo, input: without), e1 = Self.heightErrors(run, demo: demo, input: input)
        print("Höhe ohne/mit Gelände:", e0, e1)
        #expect(e1.rms < e0.rms)
        #expect(e1.rms < 2)
    }

    /// Teilstücke nach dem Umstecken übernehmen Höhe und Barometer-Versatz: keine Treppe (KORREKTUR2 2.2).
    @Test(arguments: [false, true])
    func piecesContinueHeightWithoutStep(blockedBarometer: Bool) async throws {
        var demo = try await FusionTests.loadDemo()
        if blockedBarometer {
            demo.altitudes = demo.altitudes.enumerated().map { var r = $0.element; r.relativeAltitude = 0.1 * sin(Double($0.offset)); return r }
        }
        var input = try #require(demo.input())
        let offset = input.startDate.timeIntervalSince(demo.start)
        // zweimal umgesteckt (60 s und 100 s): drei Teilstücke
        for (at, angle) in [(60.0, Double.pi / 2), (100.0, -Double.pi / 3)] {
            let rot = SO3.exp(SIMD3(angle, 0, 0)), q = SO3.quaternion(rot)
            for i in input.imu.indices where input.imu[i].t + offset > at {
                input.imu[i].q = input.imu[i].q * q
                input.imu[i].f = rot.transpose * input.imu[i].f
                input.imu[i].w = rot.transpose * input.imu[i].w
            }
        }
        let run = try #require(FusionEngine.fuse(input))
        #expect(run.quality.repositions.count == 2)
        for b in run.quality.repositions {
            let i = try #require(run.samples.firstIndex { $0.t >= b })
            let step = abs(run.samples[i].up - run.samples[i - 1].up)
            #expect(step < 0.5, "Höhensprung \(step) m an der Grenze \(b) s")
        }
    }
}
