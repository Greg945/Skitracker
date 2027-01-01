import SwiftUI

/// Beste Zeit eines Freunds auf einer Piste.
struct FriendTime: Identifiable {
    var rater: CrewRatings.Rater
    var time: PisteTime
    var id: String { rater.id }
}

extension AppEnvironment {
    /// Beste Zeiten aller Freunde je Piste, dazu die von Alex, solange der Beispielfreund mitfährt.
    private var allFriendTimes: [(rater: CrewRatings.Rater, times: [String: PisteTime])] {
        var all = crewLive.friends.compactMap { f -> (rater: CrewRatings.Rater, times: [String: PisteTime])? in
            guard let times = crewLive.friendRatings[f.id]?.times, !times.isEmpty else { return nil }
            return (CrewRatings.Rater(id: f.id, name: f.name, color: f.color), times)
        }
        if crew.showDemoFriend, !pisteTimes.demo.isEmpty {
            all.append((CrewRatings.Rater(id: DemoFriend.id, name: DemoFriend.name, color: DemoFriend.color, isDemo: true), pisteTimes.demo))
        }
        return all
    }

    /// Zeiten deiner Freunde auf einer Piste, die schnellste zuerst.
    func friendTimes(on key: String) -> [FriendTime] {
        allFriendTimes.compactMap { f in f.times[key].map { FriendTime(rater: f.rater, time: $0) } }.sorted { $0.time.pace < $1.time.pace }
    }

    /// Alle Pisten, auf denen es von dir und dem Freund eine Zeit gibt, nach Nummer.
    func duels(with friendID: String) -> [(key: String, duel: PisteTime.Duel)] {
        guard let times = allFriendTimes.first(where: { $0.rater.id == friendID })?.times else { return [] }
        return times.compactMap { key, t in pisteTimes.times[key]?.duel(against: t).map { (key, $0) } }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }

    /// Eigene Bestzeiten nachrechnen (nur neue und geänderte Tage) und bei einer neuen den Freunden schicken.
    func refreshPisteTimes() async {
        guard let resort = defaultResort else { return }
        if crew.showDemoFriend { await pisteTimes.prepareDemo(resort: resort) }
        if await pisteTimes.refresh(repository: repository, resort: resort) { crewLive.ratingsChanged() }
    }
}

enum DuelText {
    static func gap(_ d: PisteTime.Duel) -> String {
        let s = Int(abs(d.gap).rounded())
        if s == 0 { return String(localized: "gleich schnell") }
        return d.gap < 0 ? String(localized: "du bist \(s) s schneller") : String(localized: "\(s) s schneller als du")
    }

    private static func place(_ part: PisteTime.Part) -> String {
        switch part {
        case .top: String(localized: "oben")
        case .middle: String(localized: "in der Mitte")
        case .bottom: String(localized: "unten")
        }
    }

    /// „Du verlierst unten 4 s und gewinnst oben 2 s.“; nil = überall ähnlich schnell.
    static func whereLost(_ d: PisteTime.Duel) -> String? {
        let lost = d.worst.map { String(localized: "verlierst \(place($0.part)) \(Int($0.gap.rounded())) s") }
        let won = d.best.map { String(localized: "gewinnst \(place($0.part)) \(Int(abs($0.gap).rounded())) s") }
        let parts = [lost, won].compactMap { $0 }
        return parts.isEmpty ? nil : String(localized: "Du \(parts.joined(separator: String(localized: " und "))).")
    }
}

/// Im Pistenblatt: deine beste Fahrt gegen die deiner Freunde, gemessen auf dem gemeinsamen Stück. Ohne Zeiten von Freunden erscheint nichts.
struct FriendTimesSection: View {
    @Environment(AppEnvironment.self) private var environment
    let key: String

    var body: some View {
        let friends = environment.friendTimes(on: key), own = environment.pisteTimes.times[key]
        if !friends.isEmpty {
            Section {
                ForEach(friends) { f in row(f, duel: own?.duel(against: f.time)) }
            } header: {
                Text("Zeit gegen Freunde")
            } footer: {
                Text(own == nil ? "Den Vergleich gibt es, sobald du die Piste fast ganz gefahren bist."
                     : "Jeweils die beste Fahrt, auf dem Stück, das ihr beide gefahren seid. Stehzeiten zählen mit.")
            }
            .accessibilityIdentifier("map.detail.friendTimes")
        }
    }

    private func row(_ f: FriendTime, duel: PisteTime.Duel?) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            RiderAvatar(id: f.rater.id, initial: f.rater.initial, color: f.rater.color, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Spacing.xs) {
                    Text(f.rater.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if f.rater.isDemo { StickerChip(text: "Beispiel", fill: Theme.cobaltSoft).scaleEffect(0.85) }
                }
                if let duel {
                    Text(DuelText.gap(duel)).font(.footnote.weight(.semibold)).foregroundStyle(duel.gap <= -0.5 ? Theme.markerInk : Theme.textSecondary)
                    if let text = DuelText.whereLost(duel) { Text(text).font(.caption).foregroundStyle(Theme.textSecondary) }
                } else {
                    Text("am \(f.time.date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT"))))")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: Spacing.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.duration(duel?.other ?? f.time.seconds)).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                Text(duel.map { String(localized: "du \(Format.duration($0.mine))") } ?? String(localized: "max \(f.time.topSpeed) km/h"))
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Im Freundesprofil: auf welchen Pisten wer schneller ist. Zugeklappt, denn es können viele sein.
struct FriendDuelsCard: View {
    @Environment(AppEnvironment.self) private var environment
    let friendID: String
    let name: String

    var body: some View {
        let duels = environment.duels(with: friendID)
        if !duels.isEmpty {
            FoldCard("Zeitvergleich", summary: String(localized: "du \(duels.count { $0.duel.gap <= -0.5 }) von \(duels.count) schneller"), identifier: "friend.duels") {
                ForEach(duels, id: \.key) { d in
                    HStack(spacing: Spacing.s) {
                        Text(environment.defaultResort?.title(forGroup: d.key) ?? d.key)
                            .font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Spacer(minLength: Spacing.s)
                        Text(result(d.duel)).font(.footnote.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(d.duel.gap <= -0.5 ? Theme.markerInk : Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("Jeweils die beste Fahrt auf dem Stück, das ihr beide gefahren seid.")
            }
        }
    }

    private func result(_ d: PisteTime.Duel) -> String {
        let s = Int(abs(d.gap).rounded())
        if s == 0 { return String(localized: "gleich schnell") }
        return d.gap < 0 ? String(localized: "du \(s) s schneller") : String(localized: "\(name) \(s) s schneller")
    }
}

#Preview {
    List { FriendTimesSection(key: "piste:11") }.environment(AppEnvironment.preview)
}
