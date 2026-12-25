import Foundation
import Testing
@testable import Skitracker

struct ControlColumnTests {
    /// Unter der Tafel darf kein halber Knopf hervorschauen, einer bleibt aber immer.
    @Test(arguments: [(-40.0, 1), (0, 1), (60, 1), (104, 1), (105, 2), (158, 3), (211, 4)])
    func onlyWholeButtonsCount(height: Double, expected: Int) {
        #expect(ControlColumn.capacity(in: height) == expected)
    }

    @Test func withoutBoardAllFit() {
        #expect(ControlColumn.capacity(in: .infinity) == .max)
    }
}
