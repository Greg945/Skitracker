import Foundation
import Testing
import UserNotifications
@testable import Skitracker

/// „Wie war die Piste?“ gleich nach der Abfahrt: wann gefragt wird und nach welchen Pisten.
@MainActor
struct RatingPromptTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func segment(_ kind: SegmentKind, _ from: Double, _ to: Double, descent: Double = 0) -> Segment {
        Segment(kind: kind, start: t0 + from, end: t0 + to, startIndex: 0, endIndex: 1, distance: 1000, descent: descent, maxSpeed: 10)
    }

    private func match(_ key: String?, _ distance: Double) -> ElementMatch {
        ElementMatch(key: key, elementID: nil, startIndex: 0, endIndex: 1, distance: distance)
    }

    @Test func asksOnceTheRunIsReallyOver() {
        let run = segment(.run, 0, 200, descent: 300)
        #expect(RatingPrompt.finishedRun(in: [run]) == nil)
        #expect(RatingPrompt.finishedRun(in: [run, segment(.queue, 200, 230)]) == 0)
        #expect(RatingPrompt.finishedRun(in: [run, segment(.lift, 200, 260)]) == 0)
        // Kurz auf die anderen warten ist kein Ende, die Hütte schon.
        #expect(RatingPrompt.finishedRun(in: [run, segment(.pause, 200, 290)]) == nil)
        #expect(RatingPrompt.finishedRun(in: [run, segment(.pause, 200, 420)]) == 0)
        #expect(RatingPrompt.finishedRun(in: [segment(.run, 0, 20, descent: 12), segment(.lift, 20, 90)]) == nil)
        #expect(RatingPrompt.finishedRun(in: [segment(.lift, 0, 300)]) == nil)
    }

    @Test func onlyNumberedPistesWithoutStarsAndEnoughDistance() {
        let matches = [match("piste:12", 900), match(nil, 400), match("piste:13", 1500), match("piste:8", 100), match("way:9", 2000)]
        let numbered: Set = ["piste:12", "piste:13", "piste:8", "piste:1"]
        #expect(RatingPrompt.pistes(of: matches, numbered: numbered, rated: []) == ["piste:13", "piste:12"])
        #expect(RatingPrompt.pistes(of: matches, numbered: numbered, rated: ["piste:13"]) == ["piste:12"])
        #expect(RatingPrompt.pistes(of: [match("piste:8", 150)], numbered: numbered, rated: []) == ["piste:8"])   // kurz, aber alles
    }

    @Test func starsFromTheNotification() {
        #expect(RatingPromptService.stars(from: "piste.rate.4") == 4)
        #expect(RatingPromptService.stars(from: "piste.rate.9") == nil)
        #expect(RatingPromptService.stars(from: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
        #expect(RatingPromptService.category.actions.count == 5)
    }

    /// Ein ganzer Tag aus dem Replay: nach jeder Abfahrt höchstens eine Frage, Bewertetes nicht noch einmal.
    @Test func aWholeDayAsksOncePerRun() async throws {
        let env = AppEnvironment(inMemory: true)
        let prompt = env.ratingPrompt
        var asked: [String] = [], withdrawn = 0
        prompt.notify = { piste in
            asked.append(piste.groupKey)
            env.ratings.rate(piste.groupKey, stars: 4)
        }
        prompt.withdraw = { withdrawn += 1 }
        env.settings.replayFileName = "ischgl_real_day.skireplay"
        env.settings.replaySpeed = 0
        await env.tracking.start()
        for _ in 0..<300 where env.tracking.state != .idle { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(!asked.isEmpty && asked.count <= 5)
        #expect(Set(asked).count == asked.count)
        #expect(asked.first == "piste:13" || asked.first == "piste:12")
        #expect(prompt.current == nil)   // Tag vorbei
        #expect(withdrawn > 0)
    }

    @Test func theQuestionExpires() async throws {
        let env = AppEnvironment(inMemory: true)
        let resort = try #require(env.defaultResort), piste = try #require(resort.piste(forGroup: "piste:13"))
        let line = piste.line
        var now = t0
        let name = "rating.prompt.tests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let prompt = RatingPromptService(defaults: defaults) { now }
        let points: [TrackPoint] = line.enumerated().map { (i: Int, p: GeoPoint) -> TrackPoint in
            TrackPoint(timestamp: t0.addingTimeInterval(Double(i) * 3), coordinate: p, altitude: 2700 - Double(i), speed: 10, horizontalAccuracy: 5)
        }
        let end = Double(points.count) * 3
        var run = segment(.run, 0, end, descent: 300)
        run.endIndex = points.count - 1
        let segments = [run, segment(.lift, end, end + 60)]
        func ask() async { prompt.reset(); await prompt.runFinished(segments, points: points, descent: 300, resort: resort) }

        await ask()
        #expect(prompt.current?.keys.first == "piste:13")
        #expect(prompt.lockScreenKey == "piste:13")
        prompt.update(descent: 310)
        #expect(prompt.current != nil)
        prompt.update(descent: 340)   // wieder unterwegs
        #expect(prompt.current == nil)

        await ask()
        now += 31 * 60
        prompt.update(descent: 300)
        #expect(prompt.current == nil)

        prompt.reminds = false
        await ask()
        #expect(prompt.current != nil && prompt.lockScreenKey == nil)   // auf der Tafel ja, sonst nirgends
        #expect(!RatingPromptService(defaults: defaults).reminds)
    }
}
