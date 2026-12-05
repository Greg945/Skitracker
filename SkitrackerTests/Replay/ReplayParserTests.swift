import Foundation
import Testing
@testable import Skitracker

struct ReplayParserTests {
    private let sample = """
    {"type":"header","version":1,"name":"Test","startDate":"2026-01-15T08:45:00Z","source":"unit"}
    {"t":0,"type":"truth","kind":"lift"}
    {"t":0,"type":"location","lat":47.0,"lon":10.3,"alt":1400,"hAcc":5,"speed":6,"speedAcc":0.5,"course":90}
    {"t":2,"type":"altitude","rel":12.5,"pressure":85.1}
    {"t":1,"type":"activity","activity":"walking","confidence":"high"}
    {"t":3,"type":"somethingNew","x":1}
    {"t":4,"type":"truth","kind":"run"}
    """

    @Test func parsesHeaderEventsAndTruth() throws {
        let log = try ReplayParser.parse(Data(sample.utf8))
        #expect(log.header.name == "Test")
        #expect(log.header.version == 1)
        #expect(log.entries.count == 3)          // unbekannter Typ und truth zählen nicht
        #expect(log.truth.map(\.kind) == [.lift, .run])
        #expect(log.entries.map(\.offset) == [0, 1, 2])   // nach Zeit sortiert
        #expect(log.truthKind(at: 3.9) == .lift)
        #expect(log.truthKind(at: 4) == .run)
    }

    @Test func locationFieldsAndTimestampsAreMapped() throws {
        let log = try ReplayParser.parse(Data(sample.utf8))
        guard case .location(let r) = log.entries[0].event else {
            Issue.record("erstes Ereignis ist keine Position"); return
        }
        #expect(r.coordinate == GeoPoint(latitude: 47.0, longitude: 10.3))
        #expect(r.altitude == 1400)
        #expect(r.speed == 6)
        #expect(r.timestamp == log.header.startDate)
        #expect(log.entries[2].event.timestamp == log.header.startDate.addingTimeInterval(2))
    }

    @Test func rejectsMissingHeaderEmptyFileAndNewerVersions() {
        #expect(throws: ReplayError.emptyFile) { try ReplayParser.parse(Data()) }
        #expect(throws: ReplayError.missingHeader) {
            try ReplayParser.parse(Data(#"{"t":0,"type":"location","lat":1,"lon":2}"#.utf8))
        }
        #expect(throws: ReplayError.unsupportedVersion(99)) {
            try ReplayParser.parse(Data(#"{"type":"header","version":99,"name":"x","startDate":"2026-01-01T00:00:00Z"}"#.utf8))
        }
    }

    @Test func reportsBrokenLineNumber() {
        let broken = sample.replacingOccurrences(of: #"{"t":2,"type":"altitude","rel":12.5,"pressure":85.1}"#, with: "kaputt")
        #expect(throws: ReplayError.invalidLine(4)) { try ReplayParser.parse(Data(broken.utf8)) }
    }
}
