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
        // Weltkarte offline: Welt, Alpenraum und Skigebiet als eigene Quellen.
        let style = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let sources = try #require(style["sources"] as? [String: Any])
        #expect(Set(sources.keys).isSuperset(of: ["world", "alps", "basemap", "hillshade"]))
        #expect((sources["hillshade"] as? [String: Any])?["type"] as? String == "image")
        #expect(sources["online"] == nil)
        // Kein weißes Rechteck um das Skigebiet.
        let ids = try #require(style["layers"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        #expect(ids.contains("alps-earth") && !ids.contains("basemap-earth"))
        print("Metal:", MetalSupport.details)
    }

    @Test func onlineStyleAddsDetailSourceBelowTheResort() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try MapStyle.prepare(resortID: "ischgl", online: true, directory: dir)
        let style = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let sources = try #require(style["sources"] as? [String: Any])
        let online = try #require(sources["online"] as? [String: Any])
        #expect((online["url"] as? String)?.hasPrefix("https://") == true)
        let ids = try #require(style["layers"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        let lastOnline = try #require(ids.lastIndex { $0.hasPrefix("online-") })
        let firstResort = try #require(ids.firstIndex { $0.hasPrefix("basemap-") })
        let lastWorld = try #require(ids.lastIndex { $0.hasPrefix("world-") })
        #expect(lastWorld < lastOnline && lastOnline < firstResort)
        #expect(Set(ids).count == ids.count)   // eindeutige Ebenen-IDs
    }
}
