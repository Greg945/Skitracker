import Foundation
import Testing
@testable import Skitracker

struct SnowboardCourseTests {
    /// Prüft jedes Bild jeder Übung und meldet den ersten Verstoß je Bewegung (ein `#expect` je Bild wäre zu langsam).
    private func eachFrame(_ problem: (Drill, Double, RiderState) -> String?) {
        for drill in SnowboardCourse.drills {
            for (i, motion) in drill.motions.enumerated() {
                let found = stride(from: 0, through: motion.duration, by: 0.05).lazy.compactMap { problem(drill, $0, motion.state($0)) }.first
                #expect(found == nil, "\(drill.id) \(i): \(found ?? "")")
            }
        }
    }

    @Test func drillsAreComplete() {
        let drills = SnowboardCourse.drills
        #expect(drills.count == 22)
        #expect(Set(drills.map(\.id)).count == drills.count)
        for d in drills {
            #expect(d.steps.count >= 3 && !d.mistakes.isEmpty, "\(d.id)")
            #expect(d.video?.isValid ?? true, "\(d.id)")
            #expect(d.motion === d.motions[0], "\(d.id)")
            for m in d.motions {
                #expect(m.captions[0].time == 0, "\(d.id)")
                #expect(zip(m.captions, m.captions.dropFirst()).allSatisfy { $0.time < $1.time } && m.captions.last!.time < m.duration, "\(d.id)")
            }
        }
    }

    /// Belastet ist die Kante auf der Bergseite: sonst zeigt die Animation einen Sturz als richtige Technik.
    @Test func loadedEdgeIsNeverOnTheDownhillSide() {
        eachFrame { _, t, s in
            // Beim Carven fährt das Board genau in Richtung der Nose: Es kann nicht verkanten und darf früh auf die neue Kante.
            let carved = abs(s.yaw - s.heading) < 0.5 && s.speed > 3
            if s.engaged == .flat || carved { return nil }
            let toe = RiderPose(s).along.x
            let downhill = s.engaged == .toe ? toe : -toe
            return downhill <= 0.05 ? nil : "at \(t): loaded edge points downhill (\(downhill))"
        }
    }

    /// Das Board rutscht nie zur belasteten Kante hin (Verkanten).
    @Test func boardNeverSlidesOntoTheLoadedEdge() {
        eachFrame { _, t, s in
            if s.engaged == .flat || s.speed <= 0.05 { return nil }
            let drift = sin((s.yaw - s.heading).radians) * (s.engaged == .toe ? 1 : -1)
            return drift <= 0.03 ? nil : "at \(t): catches the edge (\(drift), yaw \(s.yaw), heading \(s.heading))"
        }
    }

    @Test func bodyHoldsTogether() {
        eachFrame { _, t, s in
            let p = RiderPose(s)
            for (a, k, h) in [(p.frontAnkle, p.frontKnee, p.frontHip), (p.backAnkle, p.backKnee, p.backHip)] {
                if abs((k - a).length - RiderPose.bone) > 0.01 { return "shin at \(t)" }
                if abs((h - k).length - RiderPose.bone) > 0.05 { return "thigh at \(t)" }
            }
            let joints = [p.hips, p.chest, p.head, p.frontKnee, p.backKnee, p.frontHand, p.backHand, p.frontAnkle, p.backAnkle]
            if joints.contains(where: { $0.z < 0.02 }) { return "below the snow at \(t)" }
            // Tiefster Punkt des Boards liegt auf dem Schnee.
            let corners = [1.0, -1.0].flatMap { a in [1.0, -1.0].map { p.onBoard(a * RiderPose.contact, $0 * RiderPose.boardWidth / 2).z } }
            return abs(corners.min()! - s.lift) <= 0.001 ? nil : "board floats at \(t)"
        }
    }

    /// Beim Sturz berührt der Körper den Schnee: Po beim Sitzen, Rücken beim Abrollen, Knie und Unterarme nach vorne.
    @Test func fallsReachTheSnow() throws {
        let falls = try #require(SnowboardCourse.drill("falling")).motions, backward = falls[0], forward = falls[1]
        let lying = backward.state(2.9), back = RiderPose(lying)
        #expect(lying.support == .back)
        #expect(back.hips.z < 0.17 && back.chest.z < 0.22)
        #expect(backward.state(5).support == .seat)
        let down = forward.state(2.8), p = RiderPose(down)
        #expect(down.support == .knees)
        #expect([p.frontKnee, p.backKnee, p.frontElbow, p.backElbow, p.frontHand, p.backHand].allSatisfy { $0.z < 0.12 })
        for m in falls { #expect(m.state(m.duration).support == .feet) }
    }

    /// Das rote Schild an der Kante darf dem Satz nicht widersprechen: Gelöst wird nur, wenn der Satz es sagt.
    @Test func edgeIsHeldWhileTheCaptionSaysSo() {
        for drill in SnowboardCourse.drills {
            for m in drill.motions {
                let wrong = stride(from: 0, to: m.duration, by: 0.05).first { t in
                    let s = m.state(t), change = m.edgeChange(t)
                    let releases = s.edge * change < 0 && abs(change) >= 14 && s.engaged != .flat
                    return releases && ["zu Ende", "Ganz tief", "quer:", "ausfahren", "halten,"].contains { m.caption(t + 0.06).contains($0) }
                }
                #expect(wrong == nil, "\(drill.id): \(wrong.map { m.caption($0) } ?? "")")
            }
        }
    }

    /// Beide Fassungen zeigen verschiedene Kanten, Switch fährt mit dem Tail voraus.
    @Test func variantsShowTheOtherEdge() throws {
        let traverse = try #require(SnowboardCourse.drill("traverse")).motions
        #expect(traverse[0].state(3).engaged == .heel)
        #expect(traverse[1].state(3).engaged == .toe)
        let s = try #require(SnowboardCourse.drill("switch")).motion.state(1.9)
        #expect(cos((s.yaw - s.heading).radians) < -0.9)
    }

    @Test func trackIsSmoothAndClamped() {
        let track = Track((1, 0), (2, 10))
        #expect(track.at(0) == 0)
        #expect(abs(track.at(1.5) - 5) < 1e-9)
        #expect(track.at(9) == 10)
    }

    @Test func nextDrillFollowsTheOrder() {
        let ids = SnowboardCourse.drills.map(\.id)
        #expect(SnowboardCourse.next(after: [])?.id == ids[0])
        #expect(SnowboardCourse.next(after: [ids[0], ids[3]])?.id == ids[1])
        #expect(SnowboardCourse.next(after: Set(ids)) == nil)
    }

    @Test func progressSurvivesARestart() throws {
        let name = "learn.tests", defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LearnStore(defaults: defaults)
        store.setMastered("skating", true)
        store.setMastered("falling", true)
        store.setMastered("falling", false)
        store.isGoofy = true
        let again = LearnStore(defaults: defaults)
        #expect(again.mastered == ["skating"])
        #expect(again.isGoofy)
    }
}
