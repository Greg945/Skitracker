import Foundation

/// Eine Anfrage an den Crew-Server mit rohen Bytes (im Test ersetzbar). Wirft bei fehlendem Netz.
nonisolated protocol ClipTransport: Sendable {
    /// `json`: Inhalt ist JSON, sonst ein verschlüsseltes Stück Video.
    func send(_ method: String, _ path: String, authorization: String, body: Data?, json: Bool) async throws -> (status: Int, data: Data)
}

/// Clips Ende-zu-Ende verschlüsselt über den Crew-Server schicken und abholen, in Stücken von 1 MiB. Bricht das Netz ab,
/// geht es beim nächsten Mal beim fehlenden Stück weiter. Format: `docs/formats.md`.
nonisolated struct ClipPost: Sendable {
    enum Failure: Error, Equatable {
        case offline, server
        /// Der Server kennt Clips noch nicht.
        case unsupported
        case notMember, noRecipient, full, tooBig
        /// Der Clip liegt nicht mehr auf dem Server.
        case gone
        case broken
        /// iOS hat die App angehalten, bevor das Video verkleinert war.
        case interrupted
    }

    /// Ein Clip, der auf dieses iPhone wartet.
    struct Incoming: Sendable {
        var id: String
        var from: String
        var parts: Int
        var header: ClipHeader
        var size: Int
    }

    typealias Progress = @MainActor @Sendable (Double) throws -> Void

    static let part = 1_048_576
    static let maxParts = 64

    let transport: any ClipTransport
    var pause: Duration = .seconds(5)

    private struct Info: Codable { var header: ClipHeader; var size: Int }
    private struct Announcement: Encodable { var id: String; var to: String; var parts: Int; var info: String }
    private struct HaveReply: Decodable { var have: [Int] }
    private struct InboxReply: Decodable {
        struct Item: Decodable { var id: String; var from: String; var parts: Int; var info: String }
        var clips: [Item]
    }
    private struct ErrorReply: Decodable { var error: String }
    private struct ClipExists: Error {}

    @concurrent func send(_ m: CrewMembership, header: ClipHeader, to: String, video: URL, progress: Progress) async throws {
        guard let seal = CrewSeal(membership: m), let id = Self.clipID(header.id), let file = try? FileHandle(forReadingFrom: video) else { throw Failure.broken }
        defer { try? file.close() }
        guard let size = (try? file.seekToEnd()).map({ Int($0) }), size > 0 else { throw Failure.broken }
        let parts = Self.parts(size)
        guard parts <= Self.maxParts else { throw Failure.tooBig }
        let info = try seal.sealData(JSONEncoder().encode(Info(header: header, size: size)), kind: "clip.\(id)", member: m.memberID)
        let body = try JSONEncoder().encode(Announcement(id: id, to: to, parts: parts, info: Base64URL.encode(info)))
        var have: Set<Int>
        do {
            have = try await announce(m, body)
        } catch is ClipExists {   // früher an jemand anderen geschickt
            try await discard(m, id)
            do { have = try await announce(m, body) } catch is ClipExists { throw Failure.server }
        }
        try await progress(Double(have.count) / Double(parts))
        for n in 0..<parts where !have.contains(n) {
            let length = Self.length(n, size)
            try? file.seek(toOffset: UInt64(n * Self.part))
            guard let data = try? file.read(upToCount: length), data.count == length else { throw Failure.broken }
            _ = try await request("PUT", "/\(id)/\(n)", m, body: seal.sealData(data, kind: "clip.\(id).\(n)", member: m.memberID), json: false)
            have.insert(n)
            try await progress(Double(have.count) / Double(parts))
        }
    }

    /// Was auf dieses iPhone wartet. Unlesbares fehlt; der Server räumt es nach 7 Tagen weg.
    @concurrent func inbox(_ m: CrewMembership) async throws -> [Incoming] {
        guard let seal = CrewSeal(membership: m) else { throw Failure.server }
        return try decode(InboxReply.self, await request("GET", "", m)).clips.compactMap { c in
            guard let blob = Base64URL.decode(c.info), let plain = seal.openData(blob, kind: "clip.\(c.id)", member: c.from),
                  let info = try? JSONDecoder().decode(Info.self, from: plain), info.size > 0, Self.parts(info.size) == c.parts, c.parts <= Self.maxParts,
                  Self.clipID(info.header.id) == c.id, (try? ClipFile.check(info.header)) != nil else { return nil }
            return Incoming(id: c.id, from: c.from, parts: c.parts, header: info.header, size: info.size)
        }
    }

    /// Schreibt das Video nach `target`; was von einem früheren Versuch schon da ist, bleibt.
    @concurrent func fetch(_ m: CrewMembership, _ clip: Incoming, to target: URL, progress: Progress) async throws {
        guard let seal = CrewSeal(membership: m) else { throw Failure.server }
        if !FileManager.default.fileExists(atPath: target.path) { try Data().write(to: target) }
        let file = try FileHandle(forWritingTo: target)
        defer { try? file.close() }
        let there = Int(try file.seekToEnd())
        let first = there == clip.size ? clip.parts : min(there / Self.part, clip.parts - 1)
        for n in first..<clip.parts {
            try await progress(Double(n) / Double(clip.parts))
            let sealed = try await request("GET", "/\(clip.id)/\(n)", m)
            guard let data = seal.openData(sealed, kind: "clip.\(clip.id).\(n)", member: clip.from), data.count == Self.length(n, clip.size) else { throw Failure.broken }
            try file.truncate(atOffset: UInt64(n * Self.part))
            try file.seek(toOffset: UInt64(n * Self.part))
            try file.write(contentsOf: data)
        }
    }

    /// Vom Server löschen: angekommen oder zurückgezogen.
    func discard(_ m: CrewMembership, _ id: String) async throws { _ = try await request("DELETE", "/\(id)", m) }

    private func announce(_ m: CrewMembership, _ body: Data) async throws -> Set<Int> {
        Set(try decode(HaveReply.self, await request("POST", "", m, body: body)).have)
    }

    private func request(_ method: String, _ path: String, _ m: CrewMembership, body: Data? = nil, json: Bool = true) async throws -> Data {
        var tries = 0
        while true {
            try Task.checkCancellation()
            let reply: (status: Int, data: Data)
            do {
                reply = try await transport.send(method, "v1/crews/\(m.crewID)/clips\(path)", authorization: m.authorization, body: body, json: json)
            } catch {
                try Task.checkCancellation()
                tries += 1
                if tries >= 3 { throw Failure.offline }
                try await Task.sleep(for: pause)
                continue
            }
            if (200..<300).contains(reply.status) { return reply.data }
            // Nur eindeutige Antworten des eigenen Servers zählen, nicht z. B. die Anmeldeseite eines Hotel-WLANs
            switch (try? JSONDecoder().decode(ErrorReply.self, from: reply.data))?.error {
            case "slow_down":
                tries += 1
                if tries >= 8 { throw Failure.server }
                try await Task.sleep(for: pause * 2)
            case "not_a_member", "crew_not_found": throw Failure.notMember
            case "no_recipient": throw Failure.noRecipient
            case "clips_full": throw Failure.full
            case "clip_exists": throw ClipExists()
            case "no_clip": throw Failure.gone
            case "not_found": throw Failure.unsupported
            default: throw Failure.server
            }
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw Failure.server }
    }

    static func parts(_ size: Int) -> Int { (size + part - 1) / part }
    private static func length(_ n: Int, _ size: Int) -> Int { min(part, size - n * part) }

    /// Kennung auf dem Server: die 16 Byte der UUID aus dem Clip-Kopf.
    static func clipID(_ id: String) -> String? {
        UUID(uuidString: id).map { uuid in withUnsafeBytes(of: uuid.uuid) { Base64URL.encode(Data($0)) } }
    }
}
