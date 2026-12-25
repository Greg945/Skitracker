import Foundation
import Testing
@testable import Skitracker

/// Pisten-Bewertungen: Format, Zusammenzählen, Tipps, Speicher und Backup.
@MainActor
struct PisteRatingTests {
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!

    private func book(_ ratings: [String: Int], tags: [PisteRating.Tag] = []) -> RatingBook {
        var b = RatingBook()
        for (key, stars) in ratings { b.ratings[key] = PisteRating(stars: stars, tags: tags, at: noon) }
        return b
    }

    private func crew(me: RatingBook, _ friends: RatingBook...) -> CrewRatings {
        CrewRatings(books: [(.init(id: CrewRider.me, name: "Greg", color: "#000000"), me)]
            + friends.enumerated().map { (.init(id: "f\($0)", name: "Freund \($0)", color: "#000000"), $1) })
    }

    // MARK: Format

    /// Beispiel aus docs/formats.md
    @Test func readsAndWritesTheSharedFormat() throws {
        let json = #"{"ratings":{"piste:1":{"g":["view","wide"],"n":"Früh am besten","s":5,"t":1797940800}},"reports":{"piste:1":{"c":"icy","t":1797940800}}}"#
        let book = try JSONDecoder().decode(RatingBook.self, from: Data(json.utf8))
        let r = try #require(book.ratings["piste:1"])
        #expect(r.stars == 5 && r.tags == [.view, .wide] && r.note == "Früh am besten")
        #expect(book.reports["piste:1"]?.condition == .icy)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(book), as: UTF8.self) == json)
    }

    @Test func toleratesNewerAndBrokenData() throws {
        let json = #"{"ratings":{"a":{"s":4,"g":["view","neu"],"t":1},"b":{"s":9,"t":1},"c":"?","d":{"s":3}},"reports":{"a":{"c":"lava","t":1}},"mehr":1}"#
        let book = try JSONDecoder().decode(RatingBook.self, from: Data(json.utf8))
        #expect(Set(book.ratings.keys) == ["a", "d"] && book.ratings["a"]?.tags == [.view] && book.reports.isEmpty)
        #expect(try JSONDecoder().decode(RatingBook.self, from: Data("{}".utf8)).isEmpty)
    }

    @Test func notesAreShortSingleLines() {
        #expect(PisteRating.clean("  früh \n\n am   Morgen ") == "früh am Morgen")
        #expect(PisteRating.clean(" \n ") == nil)
        #expect(PisteRating.clean(String(repeating: "a", count: 500))?.count == 100)
        #expect(PisteRating.clean(String(repeating: "👨‍👩‍👧‍👦", count: 100))!.utf8.count <= PisteRating.maxNoteBytes)
    }

    // MARK: Zustand

    @Test func conditionCountsOnlyToday() {
        #expect(PisteReport(.icy, at: noon - 3600).isCurrent(at: noon))
        #expect(!PisteReport(.icy, at: noon - 24 * 3600).isCurrent(at: noon))
        #expect(!PisteReport(.icy, at: noon + 5 * 3600).isCurrent(at: noon))
        var b = RatingBook()
        b.reports = ["a": PisteReport(.icy, at: noon - 24 * 3600)]
        #expect(b.shared(at: noon) == nil)
        b.reports["b"] = PisteReport(.powder, at: noon - 60)
        #expect(b.shared(at: noon)?.reports.keys.sorted() == ["b"])
        #expect(crew(me: b).reports(for: "a", at: noon).isEmpty)
        #expect(crew(me: b).reports(for: "b", at: noon).map(\.report.condition) == [.powder])
    }

    // MARK: Zusammenzählen

    @Test func averagesAndRanksTheCrew() throws {
        let all = crew(me: book(["a": 3, "b": 5]), book(["a": 4, "c": 5], tags: [.wide]), book(["c": 5, "a": 5], tags: [.wide, .view]))
        let a = try #require(all.summary(for: "a"))
        #expect(a.average == 4 && a.count == 3 && a.tags == [.wide, .view])
        #expect(all.summary(for: "x") == nil)
        #expect(all.ranking().map(\.key) == ["c", "b", "a"])   // gleicher Schnitt: mehr Stimmen zuerst
        #expect(all.entries(for: "a").first?.rater.isMe == true)
    }

    @Test func tipsAreLikedByFriendsAndNewToMe() {
        let all = crew(me: book(["d": 2, "e": 5]), book(["a": 5, "b": 3, "c": 5, "d": 5]), book(["a": 4, "b": 4]))
        #expect(all.tips(undriven: ["a", "b", "d", "e"]).map(\.key) == ["a"])
        #expect(crew(me: book(["a": 5])).tips(undriven: ["a"]).isEmpty)
    }

    // MARK: Speicher

    @Test func storeKeepsRatingsAndReportsChanges() {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = RatingStore(directory: dir)
        var changes = 0
        store.onChanged = { changes += 1 }
        store.rate("a", stars: 4, tags: [.view], note: "gut")
        store.rate("a", stars: 5)
        store.rate("a", stars: 5)
        #expect(changes == 2 && store.book.ratings["a"]?.note == "gut" && store.book.ratings["a"]?.tags == [.view])
        store.report("a", .icy)
        store.isShared = false
        #expect(store.shared == nil && changes == 4)
        let again = RatingStore(directory: dir)
        #expect(again.book == store.book && !again.isShared)
        again.report("a", nil)
        again.removeRating("a")
        #expect(again.book.isEmpty)
    }

    // MARK: Backup

    @Test func backupCarriesRatingsAndKeepsTheNewer() throws {
        func service(_ store: RatingStore?) throws -> BackupService {
            let b = BackupService(repository: DayRepository(container: try PersistenceController.makeContainer(inMemory: true)))
            b.ratings = store
            return b
        }
        let old = RatingStore(directory: nil, now: { [noon] in noon })
        old.rate("a", stars: 2)
        old.rate("b", stars: 4)
        let data = try service(old).exportData(appVersion: "test")
        let new = RatingStore(directory: nil, now: { [noon] in noon + 60 })
        new.rate("a", stars: 5)
        let target = try service(new)
        try target.importData(data)
        #expect(new.book.ratings["a"]?.stars == 5 && new.book.ratings["b"]?.stars == 4 && target.importedRatings == 1)
        try target.importData(data)
        #expect(target.importedRatings == 0)
        // Ohne Bewertungen bleibt das Backup wie bisher
        #expect(try !String(decoding: service(RatingStore(directory: nil)).exportData(appVersion: "test"), as: UTF8.self).contains("ratings"))
    }
}
