import Foundation
import Testing
import UIKit
@testable import Skitracker

/// Fotos am Skitag: ablegen, verkleinern, mit dem Tag löschen.
@MainActor
struct DayPhotoStoreTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func jpeg(_ width: CGFloat, _ height: CGFloat) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { c in
            UIColor.red.setFill()
            c.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.jpegData(compressionQuality: 0.8))
    }

    @Test func addsShrinksAndDeletes() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DayPhotoStore(directory: root), day = UUID()
        #expect(store.photos(of: day).isEmpty)
        #expect(await store.add(try jpeg(3000, 1500), to: day, fallback: t0 + 60))
        #expect(await store.add(try jpeg(300, 200), to: day, fallback: t0))
        #expect(await store.add(try jpeg(300, 200), to: day, fallback: t0))   // gleiche Zeit, zweites Bild
        #expect(await !store.add(Data("kein Bild".utf8), to: day, fallback: t0))
        let photos = store.photos(of: day)
        #expect(photos.map(\.time) == [t0, t0, t0 + 60])
        #expect(DayPhotoStore.image(at: photos[2].file, side: 5000)?.size == CGSize(width: 1920, height: 960))
        #expect(store.room(for: day) == DayPhotoStore.limit - 3)
        store.delete(photos[0])
        #expect(store.photos(of: day).count == 2)
        store.deleteAll(of: day)
        #expect(store.photos(of: day).isEmpty)
    }

    @Test func tellsWhereAPhotoWasTaken() throws {
        let resort = try ResortLoader().load("ischgl")
        let points = (0..<10).map {
            TrackPoint(timestamp: t0 + Double($0) * 10, coordinate: GeoPoint(latitude: 47, longitude: 10.3), altitude: 2000, speed: 5, horizontalAccuracy: 5)
        }
        var run = Segment(kind: .run, start: t0, end: t0 + 90, startIndex: 0, endIndex: 9, distance: 500, descent: 100, maxSpeed: 10)
        run.matches = [ElementMatch(key: "piste:11", elementID: nil, startIndex: 3, endIndex: 9, distance: 300)]
        #expect(PhotoPlace.title(at: t0 + 50, segments: [run], points: points, resort: resort) == resort.title(forGroup: "piste:11"))
        #expect(PhotoPlace.title(at: t0 + 500, segments: [run], points: points, resort: resort) == nil)
    }
}
