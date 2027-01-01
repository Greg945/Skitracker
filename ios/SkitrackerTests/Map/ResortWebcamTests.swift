import Foundation
import Testing
@testable import Skitracker

struct ResortWebcamTests {
    @Test func bundledListIsUsable() {
        let cams = ResortLoader().webcams("ischgl")
        #expect(cams.count == 16)
        #expect(Set(cams.map(\.url)).count == cams.count, "jede Kamera höchstens einmal")
        #expect(cams.allSatisfy { !$0.name.isEmpty && $0.url.host() == "www.ischgl.com" })
        let heights = cams.compactMap(\.elevation)
        #expect(heights == heights.sorted(by: >))
    }
}
