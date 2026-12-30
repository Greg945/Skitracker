import Foundation
import Observation

/// Deine eigenen Bewertungen, als JSON in Application Support. Die der Freunde liegen im `CrewLiveService`.
@Observable
final class RatingStore {
    private(set) var book: RatingBook
    /// Ob deine Freunde deine Bewertungen sehen.
    var isShared: Bool { didSet { if isShared != oldValue { save(); onChanged?() } } }
    @ObservationIgnored var onChanged: (() -> Void)?

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let now: () -> Date

    private struct Stored: Codable {
        var book: RatingBook
        var isShared: Bool
    }

    init(directory: URL?, now: @escaping () -> Date = { .now }) {
        file = directory?.appendingPathComponent("ratings.json")
        self.now = now
        let stored = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        book = stored?.book ?? RatingBook()
        isShared = stored?.isShared ?? true
    }

    /// Was die Freunde sehen dürfen; nil = nichts.
    var shared: RatingBook? { isShared ? book.shared(at: now()) : nil }

    /// Nur die Sterne; Eigenschaften und Kommentar bleiben.
    func rate(_ key: String, stars: Int) {
        let old = book.ratings[key]
        guard old?.stars != stars else { return }
        rate(key, stars: stars, tags: old?.tags ?? [], note: old?.note)
    }

    func rate(_ key: String, stars: Int, tags: [PisteRating.Tag], note: String?) {
        change { $0.ratings[key] = PisteRating(stars: stars, tags: tags, note: note, at: now()) }
    }

    func removeRating(_ key: String) { change { $0.ratings[key] = nil } }

    /// nil nimmt die Meldung zurück.
    func report(_ key: String, _ condition: PisteReport.Condition?) {
        change { $0.reports[key] = condition.map { PisteReport($0, at: now()) } }
    }

    /// Aus einem Backup; gibt zurück, wie viele Bewertungen dazukamen.
    @discardableResult
    func merge(_ other: RatingBook) -> Int {
        var count = 0
        change { count = $0.merge(other) }
        return count
    }

    private func change(_ edit: (inout RatingBook) -> Void) {
        var new = book
        edit(&new)
        guard new != book else { return }
        book = new
        save()
        onChanged?()
    }

    private func save() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Stored(book: book, isShared: isShared)).write(to: file, options: .atomic)
    }
}
