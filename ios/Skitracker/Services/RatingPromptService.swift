import Foundation
import Observation
import UserNotifications

/// Fragt gleich nach der Abfahrt nach Sternen für die Piste: auf der Tafel, am Sperrbildschirm und, wenn die App zu ist,
/// mit einer Mitteilung. Jede Abfahrt nur einmal, und nur Pisten ohne Sterne.
@Observable
final class RatingPromptService {
    nonisolated static let categoryID = "piste.rate"
    nonisolated static let notificationID = "piste.rate"
    nonisolated static let pisteKey = "piste"
    private static let actionPrefix = "piste.rate."
    private static let enabledKey = "ratingAfterRun"

    private(set) var current: RatingPrompt?
    /// Mitteilung und Sterne am Sperrbildschirm; auf der Tafel stehen die Sterne immer.
    var reminds: Bool { didSet { defaults.set(reminds, forKey: Self.enabledKey); if !reminds { withdraw() } } }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var asked = Date.distantPast
    @ObservationIgnored private var askedAtDescent = 0.0
    @ObservationIgnored private var lastRun: Date?
    @ObservationIgnored var rated: () -> Set<String> = { [] }
    /// Mitteilung schicken bzw. zurücknehmen; nil in Tests, Replays und bei offener App.
    @ObservationIgnored var notify: (Piste) -> Void = { _ in }
    @ObservationIgnored var withdraw: () -> Void = {}

    init(defaults: UserDefaults, now: @escaping () -> Date = { .now }) {
        self.defaults = defaults
        self.now = now
        reminds = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// `segments` beginnt mit der fertigen Abfahrt. `descent`: Höhenmeter des Tages bis jetzt.
    func runFinished(_ segments: [Segment], points: [TrackPoint], descent: Double, resort: Resort) async {
        guard let run = segments.first, run.start != lastRun else { return }
        lastRun = run.start
        let matches = await Task.detached(priority: .utility) {
            DayAnalyzer.matchFinishedRuns(segments, known: [:], points: points, resort: resort)[run.start]?.matches ?? []
        }.value
        guard lastRun == run.start else { return }   // inzwischen ist die nächste fertig
        let keys = RatingPrompt.pistes(of: matches, numbered: Set(PisteCollection.numberedPistes(of: resort).keys), rated: rated())
        withdraw()
        current = keys.isEmpty ? nil : RatingPrompt(run: run.start, keys: keys)
        asked = now()
        askedAtDescent = descent
        if reminds, let piste = keys.first.flatMap({ resort.piste(forGroup: $0) }) { notify(piste) }
    }

    /// Wer schon wieder unterwegs ist oder lange nicht geantwortet hat, wird nicht mehr nach der alten Piste gefragt.
    func update(descent: Double) {
        guard current != nil else { return }
        if descent - askedAtDescent > RatingPrompt.Tuning().minDescent || now().timeIntervalSince(asked) > RatingPrompt.Tuning().validFor { clear() }
    }

    func clear() {
        guard current != nil else { return }
        current = nil
        withdraw()
    }

    func reset() { clear(); lastRun = nil }

    /// Alles beantwortet: Die Mitteilung hat ausgedient. Die Sterne bleiben stehen, falls man sich vertippt hat.
    func ratingsChanged() {
        if let current, rated().isSuperset(of: current.keys) { withdraw() }
    }

    /// Was am Sperrbildschirm steht: die erste Piste ohne Sterne, sonst die zuletzt bewertete.
    var lockScreenKey: String? {
        guard reminds, let current else { return nil }
        let done = rated()
        return current.keys.first { !done.contains($0) } ?? current.keys.last
    }

    // MARK: Mitteilung

    /// Lange drücken zeigt die Sterne.
    static var category: UNNotificationCategory {
        UNNotificationCategory(identifier: categoryID, actions: (1...5).reversed().map {
            UNNotificationAction(identifier: actionPrefix + "\($0)", title: String(repeating: "★", count: $0) + String(repeating: "☆", count: 5 - $0))
        }, intentIdentifiers: [])
    }

    /// Sterne aus einer Antwort auf die Mitteilung; nil = nur angetippt.
    nonisolated static func stars(from action: String) -> Int? {
        guard action.hasPrefix("piste.rate."), let n = Int(action.dropFirst("piste.rate.".count)), (1...5).contains(n) else { return nil }
        return n
    }

    static func send(_ piste: Piste) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Wie war Piste \(piste.ref ?? piste.title)?")
        content.body = String(localized: "Halte die Mitteilung gedrückt und gib ihr Sterne.")
        content.categoryIdentifier = categoryID
        content.userInfo = [pisteKey: piste.groupKey]
        content.sound = .default
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notificationID, content: content, trigger: nil)) }
    }

    static func remove() { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notificationID]) }
}
