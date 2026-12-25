import Foundation

/// Zielsuche der Navi: Wer „1“ tippt, meint Piste 1 und nicht die 21. Rein und ohne Netz.
nonisolated enum GoalSearch {
    /// Passt der Titel, und wie gut? Kleiner ist besser, nil = passt nicht.
    /// 0 = Nummer genau getroffen, 1 = ein Wort beginnt so, 2 = steht irgendwo drin.
    static func rank(_ title: String, query: String) -> Int? {
        let query = fold(query), title = fold(title)
        guard !query.isEmpty else { return 0 }
        let words = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0 == query }) { return 0 }
        if title.hasPrefix(query) || words.contains(where: { $0.hasPrefix(query) }) { return 1 }
        return title.contains(query) ? 2 : nil
    }

    /// Treffer, die besten zuerst; bei gleicher Güte bleibt die Reihenfolge.
    static func matches<T>(_ all: [T], query: String, title: (T) -> String) -> [T] {
        all.enumerated().compactMap { i, item in rank(title(item), query: query).map { (rank: $0, index: i, item: item) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.item)
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_AT"))
    }
}
