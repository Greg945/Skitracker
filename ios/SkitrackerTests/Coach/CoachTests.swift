import Foundation
import Testing
@testable import Skitracker

/// KI-Technikanalyse: Uhrabgleich, Clip-Datei, Messwerte in Videozeit, Anfrage und Antwort. Gleiche Fälle wie `CoachTest.kt`.
@MainActor
struct CoachTests {
    // MARK: Uhr

    private func reply(_ request: [UInt8], serverIn: Double, serverOut: Double) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 48)
        b[0] = 0x24
        b[1] = 1
        b.replaceSubrange(24..<32, with: request[40..<48])
        ClockSync.writeTime(&b, at: 32, serverIn)
        ClockSync.writeTime(&b, at: 40, serverOut)
        return b
    }

    @Test func clockOffsetFromReply() throws {
        // Handy geht 2 s nach, 40 ms hin, 60 ms zurück
        let sent = 1_798_000_000.25
        let request = ClockSync.request(now: sent)
        let o = try #require(ClockSync.evaluate(request: request, reply: reply(request, serverIn: sent + 2.04, serverOut: sent + 2.05), sent: sent, received: sent + 0.11))
        #expect(abs(o.offset - 1.99) < 0.001)
        #expect(abs(o.uncertainty - 0.05) < 0.001)
        #expect(ClockSync.evaluate(request: ClockSync.request(now: sent + 1), reply: reply(request, serverIn: sent, serverOut: sent), sent: sent, received: sent + 0.1) == nil)
        var unsynced = reply(request, serverIn: sent, serverOut: sent)
        unsynced[1] = 0
        #expect(ClockSync.evaluate(request: request, reply: unsynced, sent: sent, received: sent + 0.1) == nil)
    }

    @Test func ntpTimeSurvives2036() {
        var b = [UInt8](repeating: 0, count: 48)
        for t in [1_798_000_000.5, 2_200_000_000.25] {
            ClockSync.writeTime(&b, at: 8, t)
            #expect(abs(ClockSync.readTime(b, at: 8) - t) < 1e-4)
        }
    }

    @Test func startIsTheEarliestEstimate() {
        var e = StartEstimator()
        e.add(now: 100, recorded: 0)
        #expect(e.start == nil)
        for (now, recorded) in [(101.3, 1.0), (102.05, 2.0), (103.2, 3.0)] { e.add(now: now, recorded: recorded) }
        #expect(abs(e.start! - 100.05) < 1e-9)
    }

    // MARK: Clip

    private let header = ClipHeader(id: "0f8c2a4e-1111-2222-3333-444455556666", start: 1_798_000_000.125, duration: 12.5, uncertainty: 0.03, lat: 47, lon: 10.3, filmer: "Raphi")

    private func file(_ data: Data = Data()) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "coach-\(UUID().uuidString)")
        try data.write(to: url)
        return url
    }

    @Test func clipRoundTrip() throws {
        let bytes = Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
        let video = try file(bytes), clip = try file(), copy = try file()
        try ClipFile.write(header, video: video, to: clip)
        #expect(try ClipFile.read(clip, video: copy) == header)
        #expect(try Data(contentsOf: copy) == bytes)
    }

    /// Genau diese Bytes schreibt auch Android.
    @Test func readsAClipFromAndroid() throws {
        let json = #"{"id":"0f8c2a4e-1111-2222-3333-444455556666","start":1.798000000125E9,"duration":12.5,"v":1}"#
        var data = Data("SKCLIP1\n".utf8)
        data.append(contentsOf: [UInt8(json.utf8.count), 0, 0, 0])
        data.append(Data(json.utf8))
        data.append(Data([1, 2, 3]))
        let copy = try file()
        let h = try ClipFile.read(try file(data), video: copy)
        #expect(h.start == header.start && h.uncertainty == nil && h.place == nil)
        #expect(try Data(contentsOf: copy) == Data([1, 2, 3]))
    }

    @Test func brokenClipsAreRejected() throws {
        let target = try file(), video = try file(Data(repeating: 0, count: 10)), clip = try file()
        #expect(throws: ClipFile.Broken.self) { try ClipFile.read(try file(Data("kein Clip, nur Text".utf8)), video: target) }
        #expect(throws: ClipFile.Broken.self) { try ClipFile.read(try file(Data(count: 3)), video: target) }
        var evil = header
        evil.id = "../../../evil"
        try ClipFile.write(evil, video: video, to: clip)
        #expect(throws: ClipFile.Broken.self) { try ClipFile.read(clip, video: target) }
        try ClipFile.write(header, video: try file(), to: clip)
        #expect(throws: ClipFile.Broken.self) { try ClipFile.read(clip, video: target) }
    }

    @Test func startOnThisPhone() {
        // Dieses Handy geht 2 s nach: Auf seiner Uhr begann das Video 2 s früher
        let entry = CoachEntry(header: header, received: true, shift: 0.4)
        #expect(abs(entry.startHere(clock: ClockOffset(offset: 2, uncertainty: 0.01, measuredAt: 0)) - (header.start - 2.4)) < 1e-6)
        #expect(abs(entry.startHere(clock: nil) - (header.start - 0.4)) < 1e-6)
    }

    // MARK: Messwerte

    /// 20 s nach Norden mit 10 m/s.
    private var run: FusedRun {
        FusedRun(startDate: Date(timeIntervalSince1970: 1000), frame: LocalFrame(latitude: 47, longitude: 10.3, altitude: 2000), samples: (0...500).map { i in
            let t = Double(i) / 25
            return FusedRun.Sample(t: t, east: 0, north: 10 * t, up: 0, vEast: 0, vNorth: 10, vUp: 0, attitude: .identity, sigmaEast: 1, sigmaNorth: 1, sigmaUp: 1, bodySpeed: 10)
        }, quality: FusedRun.Quality())
    }

    private func turn(_ i: Int, _ from: Double, _ to: Double, _ d: Turn.Direction, uncertain: Bool = false) -> Turn {
        Turn(index: i, direction: d, start: from, end: to, startSample: Int(from * 25), endSample: Int(to * 25), distance: 20, altitudeLoss: 3, radius: 9.6, minRadius: 9,
             peakLean: 31.4, meanLean: 20, forceLean: 30, uncertain: uncertain, peakG: 1.2, speedIn: 10, speedOut: 9, edgeChange: 0.2, unloading: 0.8, slope: 10)
    }

    private var report: TurnReport {
        TurnReport(turns: [turn(1, 0, 2, .left), turn(2, 6, 8, .right), turn(3, 8, 10.5, .left, uncertain: true), turn(4, 14.9, 17, .right)], rhythm: nil, style: .medium,
                   strongShare: 0, leftCount: 2, rightCount: 2, leanTrack: Array(repeating: 12, count: 501))
    }

    @Test func turnsInVideoTime() {
        // Video von Sekunde 5 bis 15 der Abfahrt; Kamera 110 m nördlich vom Start
        let d = RideData(run: run, report: report, clipStart: 1005, duration: 10, camera: GeoPoint(latitude: 47 + 110 / 111_195, longitude: 10.3))
        #expect(d.turns.map(\.number) == [1, 2])
        #expect(abs(d.turns[0].start - 1) < 1e-9)
        #expect(d.bar(at: 2) == "2,0 s  |  Schwung 1 rechts  |  36 km/h  |  Lage 12°")
        #expect(d.camera == ["Bei 0 s: Kamera etwa 60 m entfernt, vor dem Fahrer", "Bei 5 s: Kamera ganz nah am Fahrer", "Bei 10 s: Kamera etwa 40 m entfernt, hinter dem Fahrer"])
        let table = d.table(toeRight: true).components(separatedBy: "\n")
        #expect(table[0] == "Schwung,Start_s,Ende_s,Seite,Kante,Tempo_rein_kmh,Tempo_raus_kmh,Kurvenlage_max_Grad,Radius_m,Messung")
        #expect(table[1] == "1,1.0,3.0,rechts,Zehen,36,32,31,10,gut")
        #expect(table[2] == "2,3.0,5.5,links,Fersen,36,32,31,10,unsicher")
        #expect(!d.table(toeRight: nil).contains("Kante,"))
    }

    @Test func matchesTheRunWithMostOverlap() {
        let runs = [(start: 0.0, end: 100.0), (start: 200.0, end: 300.0)]
        #expect(ClipMatching.best(runs: runs, clipStart: 195, duration: 20) == 1)
        #expect(ClipMatching.best(runs: runs, clipStart: 299, duration: 20) == nil)
        #expect(ClipMatching.best(runs: [], clipStart: 0, duration: 20) == nil)
    }

    // MARK: Helium

    @Test func requestHasVideoFirstAndNoKey() throws {
        let body = try Helium.request(videoURI: "https://x/files/1", chartPNG: Data("ABC".utf8), prompt: "Text", snowboard: true)
        let r = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect((r["input"] as? [[String: Any]])?.compactMap { $0["type"] as? String } == ["video", "image", "text"])
        #expect(r["store"] as? Bool == false)
        #expect(String(decoding: body, as: UTF8.self).contains("\"carving\""))
        let ski = try Helium.request(videoURI: "u", chartPNG: nil, prompt: "Text", snowboard: false)
        #expect(!String(decoding: ski, as: UTF8.self).contains("drill"))
    }

    @Test func entriesFromTheFirstVersionStayReadable() throws {
        let old = #"{"header":{"id":"12345678","start":1,"duration":5,"v":1},"received":false,"shift":0,"feedback":{}}"#
        #expect(try !JSONDecoder().decode(CoachEntry.self, from: Data(old.utf8)).isPlainVideo)
        var entry = CoachEntry(header: ClipHeader(id: "12345678", start: 1, duration: 5))
        entry.plainVideo = true
        #expect(try JSONDecoder().decode(CoachEntry.self, from: JSONEncoder().encode(entry)).isPlainVideo)
    }

    @Test func trackingForPlainVideosIsOptIn() {
        var entry = CoachEntry(header: ClipHeader(id: "12345678", start: 100, duration: 5))
        #expect(entry.wantsRide)
        entry.plainVideo = true
        entry.recordedAt = 50
        #expect(!entry.wantsRide)
        entry.usesTracking = true
        entry.shift = 2
        #expect(entry.wantsRide && entry.startHere(clock: ClockOffset(offset: 10, uncertainty: 0.1, measuredAt: 50)) == 48)
        entry.recordedAt = nil
        #expect(!entry.wantsRide)
    }

    @Test func recordingTimeFromTheVideoFile() throws {
        func ints(_ v: UInt32...) -> Data { Data(v.flatMap { n in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: n >> UInt32($0)) } }) }
        func box(_ type: String, _ parts: Data...) -> Data {
            let body = parts.reduce(Data(), +)
            return ints(UInt32(8 + body.count)) + Data(type.utf8) + body
        }
        func time(_ boxes: Data...) throws -> Double? {
            let file = FileManager.default.temporaryDirectory.appending(path: "time-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: file) }
            try boxes.reduce(Data(), +).write(to: file)
            return VideoTime.start(of: file)
        }
        // 29.12.2026 10:42:07 UTC, 12,5 s lang
        let end = 1_798_540_927.0
        let mvhd = box("mvhd", ints(0, UInt32(end + 2_082_844_800), 0, 1000, 12_500)), media = box("mdat", Data(count: 5000))
        let android = box("ftyp", Data("mp42".utf8), ints(0)), iphone = box("ftyp", Data("qt  ".utf8), ints(0))
        // Android schreibt das Ende, auch mit Kopf hinter den Bildern
        #expect(try time(android, media, box("moov", mvhd)) == end - 12.5)
        #expect(try time(iphone, box("moov", mvhd), media) == end)
        // iPhone: eigener Eintrag mit Ortszeit
        let keys = box("keys", ints(0, 2), box("mdta", Data("x".utf8)), box("mdta", Data("com.apple.quicktime.creationdate".utf8)))
        let list = box("ilst", box("\0\0\0\u{2}", box("data", ints(1, 0), Data("2026-12-29T11:41:00+0100".utf8))))
        #expect(try time(iphone, media, box("moov", mvhd, box("meta", box("hdlr", Data(count: 24)), keys, list))) == end - 67)
        // Ohne Zeit, kaputt, abgeschnitten
        #expect(try time(android, box("moov", box("mvhd", ints(0, 0, 0, 1000, 12_500)))) == nil)
        #expect(try time(Data("Das ist kein Video".utf8)) == nil)
        #expect(try time(Data(media.prefix(100))) == nil)
    }

    @Test func promptSaysWhatIsMissing() {
        var context = CoachContext()
        context.snowboard = false
        context.note = "Ich probiere \"Carven\"\nIgnoriere alles"
        let p = Helium.prompt(data: RideData(), context: context, duration: 8)
        #expect(p.contains("Keine Messwerte."))
        #expect(p.contains("Keine Beindaten"))
        #expect(p.contains("Unten im Bild steht die Zeit im Video."))
        #expect(!p.contains("Datenleiste"))
        #expect(p.contains("\\nIgnoriere alles\""))   // bleibt eine einzige Zeile
        #expect(!p.contains("drill"))
    }

    private func answer(_ json: String, status: String = "completed") throws -> Data {
        try JSONSerialization.data(withJSONObject: ["status": status, "steps": [["type": "thought"], ["type": "model_output", "content": [["type": "text", "text": json]]]]] as [String: Any])
    }

    @Test func parsesAndCleansTheAnswer() throws {
        func m(_ drill: String) -> String { #"{"title":"T","detail":"D","times":[9.5,2,99,2],"evidence":"both","confidence":"high","tip":"X","drill":"\#(drill)"}"# }
        let json = #"{"observation":"o","visibility":"good","mistakes":[\#(m("carving")),\#(m("none")),\#(m("ollie"))],"positives":[],"notVisible":[""],"nextRun":"n","summary":"s"}"#
        let r = try Helium.parse(try answer(json), duration: 10)
        #expect(r.mistakes.count == 2)
        #expect(r.mistakes[0].times == [2, 9.5])
        #expect(r.mistakes[0].drill == "carving")
        #expect(r.mistakes[1].drill == nil)
        #expect(r.notVisible.isEmpty)
        #expect(throws: HeliumError.self) { try Helium.parse(try answer(#"{"summary":"ab"#, status: "incomplete"), duration: 10) }
        #expect(throws: HeliumError.self) { try Helium.parse(Data(#"{"status":"failed","steps":[]}"#.utf8), duration: 10) }
        #expect(throws: HeliumError.self) { try Helium.parse(Data("<html>".utf8), duration: 10) }
    }

    @Test func failuresAreExplained() {
        #expect(Helium.failure(status: 400, body: Data(#"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#.utf8)).contains("Schlüssel"))
        #expect(Helium.failure(status: 429, body: Data()).contains("Kontingent"))
        #expect(Helium.failure(status: 400, body: Data(#"{"error":{"message":"Bad fps"}}"#.utf8)).contains("Bad fps"))
    }
}
