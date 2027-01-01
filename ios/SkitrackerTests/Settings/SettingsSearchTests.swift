import Testing
@testable import Skitracker

/// Suche in den Einstellungen.
struct SettingsSearchTests {
    @Test func findsByTitleKeywordAndWithoutUmlauts() {
        #expect(SettingsItem.matching("barometer").first == .barometer)
        #expect(SettingsItem.matching("hohenmeter") == [.barometer])
        #expect(SettingsItem.matching("Höhenmeter") == [.barometer])
        #expect(SettingsItem.matching("maximal").contains(.profiles))
        #expect(SettingsItem.matching("sensor").first == .sensorLab)
        #expect(SettingsItem.matching("einspielen") == [.backup])
    }

    @Test func allWordsMustMatchAndEmptyFindsNothing() {
        #expect(SettingsItem.matching("gehen test").first == .walkingTest)
        #expect(SettingsItem.matching("barometer hotel").isEmpty)
        #expect(SettingsItem.matching("   ").isEmpty)
        #expect(SettingsItem.matching("xyz").isEmpty)
    }

    /// Steht unter Berg → Übersicht, nicht mehr bei „Entwickler“.
    @Test func findsCoachWithoutDeveloperPage() {
        #expect(SettingsItem.matching("gemini") == [.coach])
        #expect(!SettingsItem.matching("entwickler").contains(.coach))
    }

    @Test func everyEntryIsFoundByItsTitle() {
        for item in SettingsItem.allCases { #expect(SettingsItem.matching(item.title).contains(item), "\(item)") }
    }
}
