import Foundation
import Testing
@testable import Skitracker

/// Pisten-Videos im Skigebiets-Paket: Datei lesbar, Nummern echt, Ausschnitte sinnvoll.
struct PisteVideoTests {
    private func video(start: Int = 10, end: Int? = 70, id: String = "KEMhC2udgIg") -> PisteVideo {
        PisteVideo(ref: "14a", video: id, start: start, end: end, coverage: .full, title: "T", channel: "C")
    }

    @Test func bundledCatalogMatchesPistes() throws {
        let catalog = try #require(ResortLoader().videos("ischgl"))
        let resort = try ResortLoader().load("ischgl")
        #expect(catalog.format == 1)
        #expect(!catalog.videos.isEmpty)
        #expect(Set(catalog.videos.map(\.ref)).count == catalog.videos.count, "jede Piste höchstens einmal")
        for v in catalog.videos {
            #expect(v.isValid, "\(v.ref)")
            #expect(resort.piste(forGroup: "piste:\(v.ref)") != nil, "Piste \(v.ref) gibt es nicht")
            #expect(!v.title.isEmpty && !v.channel.isEmpty, "\(v.ref)")
        }
    }

    @Test func lookupUsesGroupKey() {
        let catalog = PisteVideoCatalog(format: 1, checked: "2026-12-22", videos: [video()])
        #expect(catalog.video(forPisteGroup: "piste:14a") != nil)
        #expect(catalog.video(forPisteGroup: "piste:14") == nil)
        #expect(catalog.video(forPisteGroup: "lift:14a") == nil)
    }

    @Test func rejectsBrokenEntries() {
        #expect(video().isValid)
        #expect(video(end: nil).isValid)
        #expect(!video(start: 70, end: 70).isValid)
        #expect(!video(start: -1).isValid)
        #expect(!video(id: "x');alert(1)").isValid)
        let catalog = PisteVideoCatalog(format: 1, checked: "", videos: [video(id: "kaputt")])
        #expect(catalog.video(forPisteGroup: "piste:14a") == nil)
    }

    @Test func clipBounds() {
        #expect(video().duration == 60)
        #expect(video(end: nil).duration == nil)
        #expect(video().watchURL?.absoluteString == "https://www.youtube.com/watch?v=KEMhC2udgIg&t=10s")
        #expect(YouTubeClipPlayer.html(for: video(), origin: "https://a.b").contains("START=10, END=70"))
        #expect(YouTubeClipPlayer.html(for: video(end: nil), origin: "https://a.b").contains("END=null"))
    }
}
