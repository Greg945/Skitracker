import Foundation
import Testing
@testable import Skitracker

@MainActor
struct MapStyleTests {
    @Test func styleIsWrittenWithLocalSourcesOnly() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try MapStyle.prepare(resortID: "ischgl", directory: dir)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("pmtiles://file://"))
        #expect(!text.contains("http://") && !text.contains("https://"))   // offline
        // Glyphen liegen in der Ordnerstruktur, die MapLibre erwartet.
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "glyphs/NotoSansRegular/0-255.pbf").path))
        print("Metal:", MetalSupport.details)
    }
}
