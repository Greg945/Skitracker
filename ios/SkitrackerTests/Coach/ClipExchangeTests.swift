import Foundation
import Testing
@testable import Skitracker

/// Clips an Freunde, gegen einen Server im Arbeitsspeicher (wie `ClipExchangeTest.kt`).
@MainActor
struct ClipExchangeTests {
    private let id = "0f8fad5b-d9cb-469f-a165-70867728950e"
    private let filmer = CrewMembership.founding()
    private let rider: CrewMembership
    private let third: CrewMembership
    private let server: MemoryClipServer
    private let video = Data((0..<(ClipPost.part * 5 / 2)).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })

    init() {
        rider = .joining(CrewInvite(crewID: filmer.crewID, key: filmer.key, code: "x"))
        third = .joining(CrewInvite(crewID: filmer.crewID, key: filmer.key, code: "y"))
        server = MemoryClipServer([filmer, rider, third])
    }

    private final class Phone: ClipStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "clips-\(UUID().uuidString)")
        var entries: [CoachEntry] = []
        var got: [String] = []
        var shrinks = 0
        var time = 1_000.0
        private(set) var exchange: ClipExchange!

        init(_ server: MemoryClipServer, _ me: CrewMembership?, others: [CrewMembership] = []) {
            exchange = ClipExchange(post: ClipPost(transport: server, pause: .zero), folder: folder.appending(path: "post"), now: { [unowned self] in time })
            exchange.store = self
            exchange.memberships = { others + [me].compactMap { $0 } }
            exchange.shrink = { [unowned self] from, to in
                shrinks += 1
                try FileManager.default.copyItem(at: from, to: to)
            }
            exchange.onReceived = { [unowned self] entry, from in got.append("\(entry.id) \(from)") }
        }

        func film(_ id: String, _ video: Data, to: CrewMembership) throws {
            try FileManager.default.createDirectory(at: self.video(id).deletingLastPathComponent(), withIntermediateDirectories: true)
            try video.write(to: self.video(id))
            entries = [CoachEntry(header: ClipHeader(id: id, start: 1_798_000_000, duration: 12, uncertainty: 0.03, lat: 47, lon: 10.3, filmer: "Greg"),
                                  delivery: ClipDelivery(crewID: to.crewID, to: to.memberID, name: "Anna"))]
        }

        func video(_ id: String) -> URL { folder.appending(path: "\(id)/video.mp4") }
        func setDelivery(_ delivery: ClipDelivery?, for id: String) { if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].delivery = delivery } }
        func accept(_ header: ClipHeader, video: URL) throws -> CoachEntry {
            try FileManager.default.createDirectory(at: self.video(header.id).deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: video, to: self.video(header.id))
            entries.append(CoachEntry(header: header, received: true))
            return entries[entries.count - 1]
        }
        var delivery: ClipDelivery? { entries.first?.delivery }
    }

    @Test func clipArrivesByItself() async throws {
        let a = Phone(server, filmer), b = Phone(server, rider), c = Phone(server, third)
        try a.film(id, video, to: rider)
        await a.exchange.run()
        #expect(a.delivery?.sent == true && !a.exchange.hasOutgoing && a.exchange.retryIn == nil)
        #expect(!FileManager.default.fileExists(atPath: a.folder.appending(path: "\(id)/outgoing.mp4").path))
        await c.exchange.run()
        #expect(c.entries.isEmpty)
        await b.exchange.run()
        #expect(b.got == ["\(id) \(filmer.memberID)"])
        #expect(b.entries.first?.header.filmer == "Greg" && b.entries.first?.received == true)
        #expect(try Data(contentsOf: b.video(id)) == video)
        #expect(await server.clips.isEmpty)
    }

    @Test func continuesAfterLostNetwork() async throws {
        let a = Phone(server, filmer), b = Phone(server, rider)
        try a.film(id, video, to: rider)
        await server.fail(after: 3)   // Ankündigung und zwei Stücke
        await a.exchange.run()
        #expect(a.exchange.waitingFor == .offline && a.delivery?.isWaiting == true && (a.exchange.retryIn ?? 0) > 20)
        await server.fail(after: nil)
        await a.exchange.run()   // Wartezeit läuft noch
        #expect(a.delivery?.isWaiting == true)
        await b.exchange.run()   // noch nicht vollständig
        #expect(b.got.isEmpty)
        a.time += 31
        await a.exchange.run()
        #expect(a.delivery?.sent == true && a.shrinks == 1)
        #expect(await server.uploads == 3)
        b.time += 60
        await server.fail(after: 2)   // Liste und ein Stück
        await b.exchange.run()
        #expect(b.got.isEmpty && b.exchange.retryIn != nil)
        await server.fail(after: nil)
        let before = await server.downloads
        await b.exchange.run(force: true)
        #expect(await server.downloads - before == 2)
        #expect(try Data(contentsOf: b.video(id)) == video)
    }

    @Test func oldServerKeepsTheClipWaiting() async throws {
        let a = Phone(server, filmer), b = Phone(server, rider)
        try a.film(id, video, to: rider)
        await server.setOld(true)
        await a.exchange.run()
        #expect(a.exchange.waitingFor == .unsupported && a.delivery?.isWaiting == true)
        await b.exchange.run()
        #expect(b.exchange.retryIn == nil)
        await server.setOld(false)
        await a.exchange.run(force: true)
        #expect(a.delivery?.sent == true && a.exchange.waitingFor == nil)
    }

    @Test func recipientLeftOrChanged() async throws {
        let a = Phone(server, filmer)
        try a.film(id, video, to: rider)
        a.entries[0].delivery?.to = Base64URL.random(bytes: 16)
        await a.exchange.run()
        #expect(a.delivery?.problem != nil && a.delivery?.isWaiting == false)
        // An jemand anderen, während noch ein halber Clip für den ersten liegt
        a.entries[0].delivery = ClipDelivery(crewID: filmer.crewID, to: rider.memberID, name: "Anna")
        await server.fail(after: 2)
        await a.exchange.run()
        await server.fail(after: nil)
        a.entries[0].delivery = ClipDelivery(crewID: filmer.crewID, to: third.memberID, name: "Ben")
        await a.exchange.run(force: true)
        #expect(a.delivery?.sent == true)
        #expect(await server.clips.values.map(\.to) == [third.memberID])
        // Ohne Freunde geht nichts mehr weg
        let b = Phone(server, nil)
        try b.film(id, video, to: rider)
        await b.exchange.run()
        #expect(b.delivery?.problem != nil)
    }

    /// Jeder Freund hat seine eigene Verbindung; ist eine davon schon weg, kommt der Clip über die andere trotzdem.
    @Test func findsTheRightFriendAmongMany() async throws {
        let gone = CrewMembership.founding()
        let a = Phone(server, filmer, others: [gone]), b = Phone(server, rider, others: [gone])
        try a.film(id, video, to: rider)
        await a.exchange.run()
        #expect(a.delivery?.sent == true)
        await b.exchange.run()
        #expect(b.got == ["\(id) \(filmer.memberID)"])
        // Über die beendete Verbindung geht nichts mehr, der Rest wartet deswegen nicht
        a.entries[0].delivery = ClipDelivery(crewID: gone.crewID, to: gone.memberID, name: "Ben")
        await a.exchange.run(force: true)
        #expect(a.delivery?.problem == "Du bist mit Ben nicht mehr befreundet." && a.exchange.waitingFor == nil)
    }

    @Test func brokenClipsAreClearedAwayAndStoppedAppRetries() async throws {
        let a = Phone(server, filmer), b = Phone(server, rider)
        try a.film(id, video, to: rider)
        a.exchange.shrink = { _, _ in throw CancellationError() }
        await a.exchange.run()
        #expect(a.exchange.waitingFor == .interrupted && a.delivery?.isWaiting == true)
        a.exchange.shrink = { _, _ in throw ClipFile.Broken(message: "") }   // dann eben in voller Größe
        await a.exchange.run(force: true)
        #expect(a.delivery?.sent == true)
        await server.damage()
        await b.exchange.run()
        #expect(b.got.isEmpty)
        #expect(await server.clips.isEmpty)
    }

    @Test func clipIDMatchesOtherPlatform() throws {
        #expect(ClipPost.clipID(id) == "D4-tW9nLRp-hZXCGdyiVDg")
        #expect(ClipPost.clipID(id.uppercased()) == "D4-tW9nLRp-hZXCGdyiVDg")
        #expect(ClipPost.clipID("quatsch") == nil)
        #expect(ClipPost.parts(1) == 1 && ClipPost.parts(ClipPost.part) == 1 && ClipPost.parts(ClipPost.part + 1) == 2)
        // Ältere clip.json ohne Empfänger bleibt lesbar
        let old = try JSONDecoder().decode(CoachEntry.self, from: Data(#"{"header":{"id":"a","start":1,"duration":2,"v":1},"received":false,"shift":0,"feedback":{}}"#.utf8))
        #expect(old.delivery == nil)
    }
}

/// Verhält sich wie `server/src/crew.ts`, nur im Speicher.
private actor MemoryClipServer: ClipTransport {
    struct Clip { var from: String; var to: String; var parts: Int; var info: String; var pieces: [Int: Data] = [:] }
    private let members: [String: String]
    private(set) var clips: [String: Clip] = [:]
    private(set) var uploads = 0
    private(set) var downloads = 0
    private var left: Int?
    private var old = false

    init(_ all: [CrewMembership]) { members = Dictionary(uniqueKeysWithValues: all.map { ($0.authorization, $0.memberID) }) }

    func fail(after count: Int?) { left = count }
    func setOld(_ value: Bool) { old = value }
    func damage() { for id in clips.keys { clips[id]?.pieces[1]?[100] ^= 1 } }

    func send(_ method: String, _ path: String, authorization: String, body: Data?, json: Bool) async throws -> (status: Int, data: Data) {
        if let left {
            if left <= 0 { throw URLError(.notConnectedToInternet) }
            self.left = left - 1
        }
        if old { return error(404, "not_found") }
        guard let me = members[authorization] else { return error(403, "not_a_member") }
        let rest = path.split(separator: "/").dropFirst(4).map(String.init)
        let id = rest.first ?? "", n = rest.count > 1 ? Int(rest[1]) : nil
        switch method {
        case "POST":
            struct Input: Decodable { var id: String; var to: String; var parts: Int; var info: String }
            let input = try JSONDecoder().decode(Input.self, from: body ?? Data())
            guard members.values.contains(input.to) else { return error(404, "no_recipient") }
            #expect(input.info.count <= 1400)
            let clip = clips[input.id] ?? Clip(from: me, to: input.to, parts: input.parts, info: input.info)
            guard clip.to == input.to, clip.parts == input.parts else { return error(409, "clip_exists") }
            clips[input.id] = clip
            return ok("{\"have\":[\(clip.pieces.keys.sorted().map(String.init).joined(separator: ","))]}")
        case "PUT":
            #expect((body?.count ?? 0) <= ClipPost.part + 28)
            clips[id]?.pieces[n ?? 0] = body
            uploads += 1
            return ok("{}")
        case "DELETE":
            clips[id] = nil
            return ok("{}")
        default:
            if let n {
                downloads += 1
                guard let clip = clips[id], clip.to == me, let data = clip.pieces[n] else { return error(404, "no_clip") }
                return (200, data)
            }
            let mine = clips.filter { $0.value.to == me && $0.value.pieces.count == $0.value.parts }
            return ok("{\"clips\":[" + mine.map { "{\"id\":\"\($0.key)\",\"from\":\"\($0.value.from)\",\"parts\":\($0.value.parts),\"info\":\"\($0.value.info)\"}" }.joined(separator: ",") + "]}")
        }
    }

    private func ok(_ text: String) -> (status: Int, data: Data) { (200, Data(text.utf8)) }
    private func error(_ status: Int, _ text: String) -> (status: Int, data: Data) { (status, Data("{\"error\":\"\(text)\"}".utf8)) }
}
