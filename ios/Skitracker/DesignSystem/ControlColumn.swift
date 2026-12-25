import Foundation

/// Maße der Knopfleiste auf der Karte (`MapControls`).
nonisolated enum ControlColumn {
    static let buttonHeight: CGFloat = 52
    static let separator: CGFloat = 1

    /// Wie viele Knöpfe in dieser Höhe ganz zu sehen sind, mindestens einer.
    static func capacity(in height: CGFloat) -> Int {
        guard height.isFinite else { return .max }
        return max(Int((height + separator) / (buttonHeight + separator)), 1)
    }
}
