import Foundation
import Testing
import UIKit
@testable import Skitracker

/// Profilbild: quadratisch, klein, gespeichert und wieder entfernbar.
@MainActor
struct ProfilePhotoTests {
    private func photo(_ size: CGSize) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test func cropsToSquare() throws {
        let large = try #require(ProfilePhotoStore.squareJPEG(photo(CGSize(width: 1600, height: 900))).flatMap(UIImage.init(data:)))
        #expect(large.size.width == large.size.height)
        #expect(abs(large.size.width - 512) <= 1)
        let small = try #require(ProfilePhotoStore.squareJPEG(photo(CGSize(width: 100, height: 200))).flatMap(UIImage.init(data:)))
        #expect(small.size == CGSize(width: 100, height: 100))
        #expect(ProfilePhotoStore.squareJPEG(Data("kein Bild".utf8)) == nil)
    }

    @Test func persistsAndRemoves() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ProfilePhotoStore(directory: dir)
        #expect(store.image == nil)
        try await store.set(photo(CGSize(width: 800, height: 800)))
        #expect(ProfilePhotoStore(directory: dir).image != nil)
        await #expect(throws: (any Error).self) { try await store.set(Data()) }
        #expect(store.image != nil)
        store.remove()
        #expect(ProfilePhotoStore(directory: dir).image == nil)
    }
}
