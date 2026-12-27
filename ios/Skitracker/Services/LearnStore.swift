import Foundation
import Observation

/// Snowboard lernen: welche Übungen sitzen und welcher Fuß vorne ist. Nur auf diesem Gerät, nicht im Backup.
@Observable
final class LearnStore {
    @ObservationIgnored private let defaults: UserDefaults
    private static let masteredKey = "learnMastered"
    private static let goofyKey = "learnGoofy"

    /// `Drill.id` der Übungen, die der Nutzer abgehakt hat.
    private(set) var mastered: Set<String>
    /// Rechter Fuß vorne; die Animationen werden dann gespiegelt.
    var isGoofy: Bool { didSet { defaults.set(isGoofy, forKey: Self.goofyKey) } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        mastered = Set(defaults.stringArray(forKey: Self.masteredKey) ?? [])
        isGoofy = defaults.bool(forKey: Self.goofyKey)
    }

    func setMastered(_ id: String, _ done: Bool) {
        if done { mastered.insert(id) } else { mastered.remove(id) }
        defaults.set(mastered.sorted(), forKey: Self.masteredKey)
    }
}
