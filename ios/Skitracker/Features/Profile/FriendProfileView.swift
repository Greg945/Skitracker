import SwiftUI

/// Profil eines Freunds: wo er ist, sein Tag, sein Winter und der Vergleich mit dir.
struct FriendProfileView: View {
    @Environment(AppEnvironment.self) private var environment
    let friendID: String
    @State private var message: String?

    var body: some View {
        let live = environment.crewLive
        Group {
            if let rider = environment.crewRiders.first(where: { $0.id == friendID }) {
                content(rider, member: live.friends.first { $0.id == friendID })
            } else {
                PlaceholderView(title: "Ihr seid nicht mehr befreundet", systemImage: "person.slash", message: "Dieses Profil gibt es hier nicht mehr.")
            }
        }
        .background { AppBackground() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { environment.crew.startLive() }
        .onDisappear { environment.crew.stopLive() }
        .task { await environment.crewLive.refreshRatings() }
        .task { await environment.refreshPisteTimes() }
    }

    private func content(_ rider: CrewRider, member: CrewMember?) -> some View {
        PageScroll {
            header(rider, member: member)
            if let message { Banner(text: message, systemImage: "info.circle", tint: Theme.accentText) }
            if let stats = rider.stats {
                if let today = stats.today(at: environment.crewLive.clock) {
                    SectionTitle(title: "Heute", systemImage: "sun.max")
                    TileGrid(columns: 3) {
                        StatTile(title: "Abfahrten", value: "\(today.runs)", fill: Theme.violetSoft)
                        StatTile(title: "Bergab", value: Format.altitude(today.descent), fill: Theme.violetSoft)
                        StatTile(title: "Spitze", value: Format.speed(today.topSpeed))
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("friend.today")
                }
                Text("Winter \(stats.season.name)").appText(.title).foregroundStyle(Theme.textPrimary)
                TileGrid(columns: 2) {
                    StatTile(title: "Skitage", value: "\(stats.days)", systemImage: "calendar")
                    StatTile(title: "Abfahrten", value: "\(stats.runs)", systemImage: "figure.skiing.downhill", fill: Theme.violetSoft)
                    StatTile(title: "Bergab", value: Format.altitude(stats.descent), systemImage: "arrow.down.right", fill: Theme.violetSoft)
                    StatTile(title: "Strecke", value: Format.distance(stats.distance), systemImage: "ruler")
                    StatTile(title: "Spitze", value: Format.speed(stats.topSpeed), systemImage: "gauge.with.dots.needle.67percent")
                    StatTile(title: "Pisten", value: "\(stats.pistes) von \(stats.pisteTotal)", systemImage: "flag.fill")
                    if let air = stats.longestAirtime { StatTile(title: "Längster Sprung", value: HeadToHead.Metric.airtime.format(air), systemImage: "arrow.up.forward") }
                    if let lean = stats.maxLean { StatTile(title: "Kurvenlage", value: "\(Int(lean.rounded()))°", systemImage: "angle") }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("friend.stats")
                let me = environment.crewMe
                if let mine = me.stats, mine.winter == stats.winter {
                    HeadToHeadCard(me: me, mine: mine, friend: rider, theirs: stats)
                }
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Noch keine Werte").appText(.headline).foregroundStyle(Theme.textPrimary)
                    Text("\(rider.name) braucht die neueste Version der App und muss sie einmal öffnen. Oder „Meine Werte“ ist dort ausgeschaltet.")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("friend.noStats")
            }
            FriendDuelsCard(friendID: friendID, name: rider.name)
            FavouritePistesSection(friendID: friendID)
            if let member { RemoveFriendButton(friend: member) }
        }
    }

    private func header(_ rider: CrewRider, member: CrewMember?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.m) {
                RiderAvatar(rider: rider, size: 72)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(rider.name).appText(.title).foregroundStyle(Theme.textPrimary).lineLimit(2)
                    Text(rider.isDemo ? environment.demoStatus : member?.statusText(at: environment.crewLive.clock) ?? "")
                        .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    if rider.isDemo { StickerChip(text: "Beispiel", fill: Theme.cobaltSoft) }
                }
            }
            if let point = point(rider, member) {
                HStack(spacing: Spacing.s) {
                    Button {
                        environment.router.mapMode = .map
                        environment.router.tab = .today
                    } label: { Label("Zur Karte", systemImage: "map.fill").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("friend.map")
                    Button {
                        Task { message = await environment.guide(to: point, name: rider.name) }
                    } label: { Label("Hinführen", systemImage: "location.north.line.fill").frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("friend.guide")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func point(_ rider: CrewRider, _ member: CrewMember?) -> GeoPoint? {
        rider.isDemo ? environment.crew.demoPosition?.point : member?.shownPosition(at: environment.crewLive.clock)?.point
    }
}

/// Du gegen einen Freund: Punktestand oben, je Wert ein Balken zur Seite des Führenden.
struct HeadToHeadCard: View {
    let me: CrewRider
    let mine: CrewStats
    let friend: CrewRider
    let theirs: CrewStats

    var body: some View {
        let h2h = HeadToHead(me: mine, friend: theirs)
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Kopf an Kopf").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            HStack {
                HStack(spacing: Spacing.s) {
                    RiderAvatar(rider: me, size: 40)
                    Text("Du").font(.headline.weight(.bold))
                }
                Spacer()
                Text("\(h2h.myScore) – \(h2h.theirScore)")
                    .font(.system(size: 34, weight: .heavy).width(.expanded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                HStack(spacing: Spacing.s) {
                    Text(friend.name).font(.headline.weight(.bold)).lineLimit(1)
                    RiderAvatar(rider: friend, size: 40)
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("crew.score")
            ForEach(h2h.rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.metric.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text("\(row.metric.format(row.mine)) vs \(row.metric.format(row.theirs))")
                            .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.textSecondary)
                    }
                    GeometryReader { geo in
                        let half = geo.size.width / 2
                        let rel = min(1, abs(row.difference) / max(abs(row.mine), abs(row.theirs), 0.0001))
                        ZStack {
                            Rectangle().fill(Theme.stroke).frame(width: 2).position(x: half, y: 6)
                            if let ahead = row.mineAhead {
                                Capsule()
                                    .fill(ahead ? Theme.cobalt : Color(hexString: friend.color))
                                    .frame(width: max(8, half * rel), height: 10)
                                    .position(x: ahead ? half - max(8, half * rel) / 2 : half + max(8, half * rel) / 2, y: 6)
                            }
                        }
                    }
                    .frame(height: 12)
                }
            }
        }
        .card()
    }
}

extension HeadToHead.Metric {
    var title: String {
        switch self {
        case .completion: String(localized: "Pisten")
        case .descent: String(localized: "Höhenmeter")
        case .topSpeed: String(localized: "Höchsttempo")
        case .runs: String(localized: "Abfahrten")
        case .airtime: String(localized: "Längster Sprung")
        case .lean: String(localized: "Kurvenlage")
        }
    }

    func format(_ v: Double) -> String {
        switch self {
        case .completion: "\(Int((v * 100).rounded())) %"
        case .descent: Format.altitude(v)
        case .topSpeed: Format.speed(v)
        case .runs: "\(Int(v))"
        case .airtime: v.formatted(.number.precision(.fractionLength(1))) + " s"
        case .lean: "\(Int(v.rounded()))°"
        }
    }
}

extension AppEnvironment {
    /// Du, wie dich deine Freunde sehen (mit der laufenden Aufzeichnung).
    var crewMe: CrewRider { CrewRider(id: CrewRider.me, name: crew.myName, color: crew.myColor, stats: ownCrewStats) }

    /// Alle Freunde, auch der Beispielfreund.
    var crewRiders: [CrewRider] {
        crewLive.friends.map { CrewRider(id: $0.id, name: $0.name, color: $0.color, stats: $0.stats) }
            + (crew.showDemoFriend ? [DemoFriend.rider(me: ownCrewStats, pisteTotal: crew.stats?.pisteTotal ?? 0)] : [])
    }

    var demoStatus: String {
        guard let p = crew.demoPosition else { return String(localized: "fährt gerade in Ischgl") }
        return p.onLift ? String(localized: "live: im Lift \(p.title)") : String(localized: "live: \(p.title)")
    }

    /// Navigation zu einem Freund starten und zur Karte wechseln. Gibt zurück, warum es nicht geht.
    func guide(to goal: GeoPoint, name: String) async -> String? {
        guard let resort = defaultResort, let start = ownLocation, resort.manifest.contains(start) else {
            return String(localized: "Zum Hinführen brauche ich deinen Standort im Skigebiet.")
        }
        guard await navigation.navigate(to: .point(goal, title: name), from: start, resort: resort) else {
            return String(localized: "Kein Weg zu \(name) gefunden. Vielleicht neben der Piste oder ein schwererer Weg nötig.")
        }
        router.mapMode = .map
        router.tab = .today
        return nil
    }

    /// Eigene Werte neu zusammenzählen: neuester Winter und heute. Nach dem Start, nach jedem Skitag und nach Korrekturen.
    func refreshCrewStats() async {
        let all = ((try? repository.allDays()) ?? []).filter { !$0.isActive && $0.mode == .ski }
        let overall = await SeasonTotals.compute(days: all, environment: self)
        let winter = SkiSeason.all(in: all.map(\.startDate)).max() ?? SkiSeason(containing: .now)
        let days = all.filter { SkiSeason(containing: $0.startDate) == winter }
        let totals = days.count == all.count ? overall : await SeasonTotals.compute(days: days, environment: self)
        let technique = await TechniqueTotals.compute(days: days, environment: self)
        var s = CrewStats(winter: winter.startYear)
        s.days = Set(days.map { CrewStats.Day.key($0.startDate) }).count
        s.runs = totals.runs
        s.descent = totals.descent.rounded()
        s.distance = totals.distance.rounded()
        s.topSpeed = ((totals.records.entry(.topSpeed)?.value ?? 0) * 100).rounded() / 100
        s.pistes = overall.collection?.items.count { $0.driven } ?? 0
        s.pisteTotal = overall.collection?.items.count ?? 0
        s.longestAirtime = technique.longestJump.map { ($0.value * 10).rounded() / 10 }
        s.maxLean = technique.deepestLean?.value.rounded()
        let today = days.filter { Calendar.current.isDateInToday($0.startDate) }
        if !today.isEmpty {
            s.today = .init(date: .now, runs: today.reduce(0) { $0 + $1.runCount }, descent: today.reduce(0) { $0 + $1.descent },
                            topSpeed: today.map(\.maxSpeed).max() ?? 0)
        }
        if s != crew.stats { crew.stats = s }
        await refreshPisteTimes()
    }

    /// Eigene Werte samt laufender Aufzeichnung. Ein Replay zählt nicht.
    var ownCrewStats: CrewStats? {
        guard tracking.isRecording, settings.replayFileName == nil, tracking.mode == .ski else { return crew.stats }
        let live = tracking.liveMetrics
        return (crew.stats ?? CrewStats(winter: SkiSeason(containing: .now).startYear))
            .adding(live: live.startDate ?? .now, runs: tracking.liveRuns, descent: live.descent, distance: live.distance, topSpeed: live.maxSpeed)
    }
}

#Preview {
    NavigationStack { FriendProfileView(friendID: DemoFriend.id) }
        .environment(AppEnvironment.preview)
}
