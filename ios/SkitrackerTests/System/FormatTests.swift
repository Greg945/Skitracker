import Testing
@testable import Skitracker

@Suite("Texte mit Anzahl")
@MainActor
struct FormatTests {
    @Test(arguments: [(0, "0 Abfahrten"), (1, "1 Abfahrt"), (5, "5 Abfahrten")])
    func runsUseSingularForOne(count: Int, expected: String) {
        #expect(Format.runs(count) == expected)
    }

    @Test(arguments: [(1, 0, "1 Fahrt"), (1, 1, "1 Fahrt auf 1 Piste"), (3, 0, "3 Fahrten"),
                      (3, 1, "3 Fahrten auf 1 Piste"), (18, 11, "18 Fahrten auf 11 Pisten")])
    func ridesNameThePistesOnlyWhenKnown(count: Int, pistes: Int, expected: String) {
        #expect(Format.rides(count, pistes: pistes) == expected)
    }
}
