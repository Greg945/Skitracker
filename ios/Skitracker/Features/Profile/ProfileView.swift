import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Profil: du selbst (Avatar, Summen, Bestwerte), deine Crew (Freunde, Rangliste, Kopf an Kopf),
/// Abzeichen und die Einstellungen, je als Unter-Tab.
struct ProfileView: View {
    typealias Page = AppRouter.ProfilePage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    @State private var technique: TechniqueTotals?

    private var page: Page { environment.router.profilePage }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            VStack(spacing: 0) {
                TabHeader(title: String(localized: "Profil"), subtitle: environment.crew.myName,
                          doodle: router.profilePage.doodle, doodleBlob: Theme.cobaltSoft, page: $router.profilePage,
                          pages: [(.me, String(localized: "Ich"), "person.fill"),
                                  (.crew, String(localized: "Crew"), "person.3.fill"),
                                  (.badges, String(localized: "Abzeichen"), "medal.fill"),
                                  (.settings, String(localized: "Einstellungen"), "gearshape.fill")],
                          identifier: "profile.tabs") {
                    AvatarSticker(initial: environment.crew.myName.first.map { String($0).uppercased() } ?? "?",
                                  color: environment.crew.myColor, size: 48)
                }
                Group {
                    switch page {
                    case .me: MePage(card: myCard, totals: totals, technique: technique)
                    case .crew: CrewPage(me: myCard, collection: totals?.collection)
                    case .badges: BadgesPage(collection: totals?.collection, technique: technique, totals: totals)
                    case .settings: SettingsView(embedded: true)
                    }
                }
                .transition(.page)
                .animation(Motion.enter, value: page)
            }
            .background { AppBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: days.map(\.id)) {
                totals = SeasonTotals.compute(days: days, environment: environment)
                await Task.yield()
                technique = TechniqueTotals.compute(days: days, environment: environment)
            }
        }
    }

    /// Deine eigene Crew-Karte aus den Saisonwerten.
    private var myCard: CrewCard {
        let crew = environment.crew
        var card = CrewCard(id: CrewStore.myID, name: crew.myName, color: crew.myColor, resortID: environment.defaultResort?.id ?? "")
        if let t = totals {
            card.days = t.days
            card.runs = t.runs
            card.descent = t.descent
            card.distance = t.distance
            card.topSpeed = t.records.entry(.topSpeed)?.value ?? 0
            card.pistes = t.collection?.items.filter(\.driven).map(\.key) ?? []
            card.pisteTotal = t.collection?.items.count ?? 0
        }
        card.longestAirtime = technique?.longestJump?.value
        card.maxLean = technique?.deepestLean?.value
        card.maxG = technique?.hardestTurn?.value
        return card
    }
}

// MARK: - Avatar

/// Runder Sticker mit Anfangsbuchstabe in der Farbe des Fahrers.
struct AvatarSticker: View {
    let initial: String
    let color: String
    var size: CGFloat = 44

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.42, weight: .black).width(.expanded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(Theme.hardShadow).offset(x: 2.5, y: 2.5)
                    Circle().fill(Color(hexString: color)).overlay(Circle().strokeBorder(Theme.outline, lineWidth: Sticker.border))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Ich

private struct MePage: View {
    @Environment(AppEnvironment.self) private var environment
    let card: CrewCard
    let totals: SeasonTotals?
    let technique: TechniqueTotals?
    @State private var editingName = false

    var body: some View {
        @Bindable var crew = environment.crew
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    AvatarSticker(initial: card.initial, color: card.color, size: 72)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        if editingName {
                            TextField("Dein Name", text: $crew.myName)
                                .font(.system(.title2, weight: .black).width(.expanded))
                                .textFieldStyle(.plain)
                                .submitLabel(.done)
                                .onSubmit { editingName = false }
                                .accessibilityIdentifier("profile.name")
                        } else {
                            Button { editingName = true } label: {
                                HStack(spacing: Spacing.xs) {
                                    Text(card.name).appText(.title).foregroundStyle(Theme.textPrimary)
                                    Image(systemName: "pencil").font(.caption.weight(.heavy)).foregroundStyle(Theme.textTertiary)
                                }
                            }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("profile.editName")
                        }
                        Text(card.days == 1 ? "1 Skitag diese Saison" : "\(card.days) Skitage diese Saison")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                HStack(spacing: Spacing.s) {
                    ForEach(CrewStore.palette, id: \.self) { hex in
                        Button { withAnimation(Motion.bouncy) { crew.myColor = hex } } label: {
                            Circle().fill(Color(hexString: hex))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(Theme.outline, lineWidth: hex == crew.myColor ? 3 : 1))
                                .scaleEffect(hex == crew.myColor ? 1.15 : 1)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Farbe")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()

            SectionTitle(title: "Deine Saison", systemImage: "snowflake")
            TileGrid(columns: 2) {
                StatTile(title: "Bergab", value: Format.altitude(card.descent), systemImage: "arrow.down.right")
                StatTile(title: "Strecke", value: Format.distance(card.distance), systemImage: "ruler")
                StatTile(title: "Abfahrten", value: "\(card.runs)", systemImage: "figure.skiing.downhill",
                         chart: .dots(filled: min(card.runs, 14), total: 14))
                StatTile(title: "Spitze", value: Format.speed(card.topSpeed), systemImage: "gauge.with.dots.needle.67percent")
            }
            if let collection = totals?.collection {
                Button {
                    environment.router.tab = .mountain
                    environment.router.mountainPage = .pistes
                } label: {
                    HStack(spacing: Spacing.l) {
                        PercentRing(progress: collection.progress, size: 72, lineWidth: 9)
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Text("\(collection.drivenCount) von \(collection.items.count) Pisten")
                                .font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                            if let next = collection.nextMilestone {
                                Text("noch \(next.missing) bis \(Int(next.target * 100)) %")
                                    .font(.subheadline.weight(.bold)).foregroundStyle(Theme.accentText)
                            }
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.footnote.weight(.heavy))
                    }
                    .card()
                }
                .buttonStyle(.pressable)
            }
            if let t = technique, t.hasTechnique {
                SectionTitle(title: "Bestwerte", systemImage: "bolt.fill")
                TileGrid(columns: 3) {
                    StatTile(title: "Schwung", value: (t.hardestTurn?.value ?? 0).formatted(.number.precision(.fractionLength(2))), unit: "G")
                    StatTile(title: "Lage", value: (t.deepestLean?.value ?? 0).formatted(.number.precision(.fractionLength(0))), unit: "°")
                    StatTile(title: "Sprung", value: (t.longestJump?.value ?? 0).formatted(.number.precision(.fractionLength(1))), unit: "s")
                }
            }
            ShareCardButton(card: card)
        }
    }
}

/// Teilt deine Crew-Karte als `.skicrew`-Datei (AirDrop, Nachricht …).
private struct ShareCardButton: View {
    let card: CrewCard

    private var fileURL: URL? {
        guard let data = try? card.encoded() else { return nil }
        let safe = card.name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).\(CrewCard.fileExtension)")
        try? data.write(to: url, options: .atomic)
        return url
    }

    var body: some View {
        if let url = fileURL {
            ShareLink(item: url) {
                Label("Meine Crew-Karte teilen", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("profile.shareCard")
        }
    }
}

// MARK: - Crew (P5)

private struct CrewPage: View {
    @Environment(AppEnvironment.self) private var environment
    let me: CrewCard
    let collection: PisteCollection?
    @State private var metric: HeadToHead.Metric = .completion
    @State private var opponentID: UUID?
    @State private var importing = false
    @State private var importMessage: String?

    private var friends: [CrewCard] {
        var out = environment.crew.friends
        if environment.crew.showDemoFriend, let resort = environment.defaultResort {
            out.insert(DemoFriend.card(resort: resort, collection: collection, me: me, loopPistes: environment.crew.demoLoopPistes), at: 0)
        }
        return out
    }

    var body: some View {
        let friends = friends
        let opponent = friends.first { $0.id == opponentID } ?? friends.first
        PageScroll {
            if let ahead = CrewRanking.ahead(of: me, in: friends).first {
                HStack(spacing: Spacing.m) {
                    AvatarSticker(initial: ahead.initial, color: ahead.color, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ahead.name) hat dich überholt").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.ink)
                        Text("\(percent(ahead.completion)) gegen deine \(percent(me.completion)) der Pisten")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    Spacer()
                    Button("Aufholen") {
                        environment.router.tab = .mountain
                        environment.router.mountainPage = .pistes
                    }
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Spacing.m).frame(height: 32)
                    .background { CapsuleSticker(fill: .white, offset: 2) }
                    .buttonStyle(.pressable)
                }
                .card(padding: Spacing.m, fill: Theme.marker)
                .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crew.overtaken")
            }

            if let opponent {
                HeadToHeadCard(me: me, friend: opponent)
                if friends.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.s) {
                            ForEach(friends) { f in
                                Button { withAnimation(Motion.bouncy) { opponentID = f.id } } label: {
                                    HStack(spacing: Spacing.xs) {
                                        AvatarSticker(initial: f.initial, color: f.color, size: 26)
                                        Text(f.name).font(.caption.weight(.heavy)).foregroundStyle(Theme.ink)
                                    }
                                    .padding(.trailing, Spacing.s)
                                    .padding(4)
                                    .background(Capsule().fill(f.id == opponent.id ? Theme.marker : Theme.surface)
                                        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5)))
                                }
                                .buttonStyle(.pressable)
                            }
                        }
                    }
                }
            }

            SectionTitle(title: "Rangliste \(environment.defaultResort?.manifest.name ?? "")", systemImage: "list.number")
            GroupPicker(selection: $metric, options: [(.completion, String(localized: "Pisten")), (.descent, String(localized: "Höhenmeter")),
                                                      (.topSpeed, String(localized: "Tempo")), (.runs, String(localized: "Fahrten"))])
                .accessibilityIdentifier("crew.metric")
            LeaderboardCard(entries: CrewRanking.ranked(friends + [me], by: metric), meID: me.id, metric: metric)

            SectionTitle(title: "Freunde", systemImage: "person.3.fill")
            VStack(spacing: 0) {
                ForEach(friends) { f in
                    HStack(spacing: Spacing.m) {
                        AvatarSticker(initial: f.initial, color: f.color, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: Spacing.xs) {
                                Text(f.name).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                                if f.isDemo { StickerChip(text: "Beispiel", fill: Theme.cobaltSoft).scaleEffect(0.85) }
                            }
                            Text(f.isDemo ? demoStatus : String(localized: "Stand \(f.updated.formatted(date: .abbreviated, time: .omitted))"))
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        }
                        Spacer()
                        if f.isDemo {
                            Button {
                                environment.router.tab = .today
                            } label: {
                                Image(systemName: "map.fill")
                            }
                            .buttonStyle(RoundIconButtonStyle(size: 36))
                            .accessibilityLabel("Auf der Karte zeigen")
                            .accessibilityIdentifier("crew.showOnMap")
                        } else {
                            Menu {
                                Button("Entfernen", systemImage: "trash", role: .destructive) { environment.crew.remove(f) }
                            } label: {
                                Image(systemName: "ellipsis")
                            }
                            .buttonStyle(RoundIconButtonStyle(size: 36))
                        }
                    }
                    .padding(.vertical, Spacing.s)
                    if f.id != friends.last?.id { Divider().overlay(Theme.stroke) }
                }
            }
            .card(padding: Spacing.m)
            Toggle(isOn: Bindable(environment.crew).showDemoFriend) {
                Label("Beispielfreund Alex fährt mit", systemImage: "figure.skiing.downhill")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(Theme.cobalt)
            .card(padding: Spacing.m)
            .accessibilityIdentifier("crew.demoToggle")

            Button { importing = true } label: {
                Label("Crew-Karte eines Freunds importieren", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("crew.import")
            if let importMessage {
                Banner(text: importMessage, systemImage: "info.circle", tint: Theme.accentText)
            }
            Text("Ohne Server: Freunde schicken dir ihre Crew-Karte (Profil → Ich → „Meine Crew-Karte teilen“), du importierst sie hier. Live-Positionen echter Freunde kommen mit einem Server später.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: CrewCard.fileExtension) ?? .json, .json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let card = try environment.crew.importCard(Data(contentsOf: url))
                importMessage = String(localized: "\(card.name) ist jetzt in deiner Crew.")
            } catch {
                importMessage = error.localizedDescription
            }
        }
        .onAppear { environment.crew.startLive() }
        .onDisappear { environment.crew.stopLive() }
    }

    private var demoStatus: String {
        guard let p = environment.crew.demoPosition else { return String(localized: "fährt gerade in Ischgl") }
        return p.onLift ? String(localized: "live: im Lift \(p.title)") : String(localized: "live: \(p.title)")
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}

/// Kopf an Kopf wie bei Nieve: Punktestand oben, je Wert ein Balken zur Seite des Führenden.
private struct HeadToHeadCard: View {
    let me: CrewCard
    let friend: CrewCard

    var body: some View {
        let h2h = HeadToHead(me: me, friend: friend)
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Kopf an Kopf").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
            HStack {
                HStack(spacing: Spacing.s) {
                    AvatarSticker(initial: me.initial, color: me.color, size: 40)
                    Text("Du").font(.headline.weight(.heavy))
                }
                Spacer()
                Text("\(h2h.myScore) – \(h2h.theirScore)")
                    .font(.system(size: 34, weight: .black).width(.expanded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                HStack(spacing: Spacing.s) {
                    Text(friend.name).font(.headline.weight(.heavy))
                    AvatarSticker(initial: friend.initial, color: friend.color, size: 40)
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("crew.score")
            ForEach(h2h.rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title(row.metric)).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text("\(format(row.metric, row.mine)) vs \(format(row.metric, row.theirs))")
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

    private func title(_ m: HeadToHead.Metric) -> String {
        switch m {
        case .completion: String(localized: "Pisten")
        case .descent: String(localized: "Höhenmeter")
        case .topSpeed: String(localized: "Höchsttempo")
        case .runs: String(localized: "Abfahrten")
        case .airtime: String(localized: "Längster Sprung")
        case .lean: String(localized: "Kurvenlage")
        }
    }

    private func format(_ m: HeadToHead.Metric, _ v: Double) -> String {
        switch m {
        case .completion: "\(Int((v * 100).rounded())) %"
        case .descent: Format.altitude(v)
        case .topSpeed: Format.speed(v)
        case .runs: "\(Int(v))"
        case .airtime: v.formatted(.number.precision(.fractionLength(1))) + " s"
        case .lean: "\(Int(v.rounded()))°"
        }
    }
}

/// Rangliste mit Podest-Farben; du bist hervorgehoben.
private struct LeaderboardCard: View {
    let entries: [CrewCard]
    let meID: UUID
    let metric: HeadToHead.Metric

    var body: some View {
        VStack(spacing: Spacing.s) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { i, card in
                HStack(spacing: Spacing.m) {
                    Text("\(i + 1)")
                        .font(.system(.headline, weight: .black).width(.expanded))
                        .foregroundStyle(i == 1 ? Theme.onAccent : Theme.ink)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(i == 0 ? Theme.marker : i == 1 ? Theme.cobalt : Theme.field)
                            .overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)))
                    AvatarSticker(initial: card.initial, color: card.color, size: 30)
                    Text(card.id == meID ? String(localized: "Du") : card.name)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(value(card)).font(.subheadline.weight(.black)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                }
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
                    .fill(card.id == meID ? Theme.cobaltSoft : .clear))
            }
        }
        .card(padding: Spacing.m)
        .animation(Motion.bouncy, value: metric)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crew.leaderboard")
    }

    private func value(_ c: CrewCard) -> String {
        switch metric {
        case .completion: "\(Int((c.completion * 100).rounded())) %"
        case .descent: Format.altitude(c.descent)
        case .topSpeed: Format.speed(c.topSpeed)
        case .runs: "\(c.runs)"
        case .airtime: (c.longestAirtime ?? 0).formatted(.number.precision(.fractionLength(1))) + " s"
        case .lean: "\(Int((c.maxLean ?? 0).rounded()))°"
        }
    }
}

// MARK: - Abzeichen

/// Abzeichen als Medaillen auf dunklem Grund (Bronze/Silber/Gold nach Fortschritt), wie ein Trophäenschrank.
private struct BadgesPage: View {
    let collection: PisteCollection?
    let technique: TechniqueTotals?
    let totals: SeasonTotals?

    struct Medal: Identifiable {
        var id: String
        var title: String
        var detail: String
        var systemImage: String
        /// 0…1
        var progress: Double
        var tier: Int { progress >= 1 ? 3 : progress >= 0.5 ? 2 : progress > 0 ? 1 : 0 }
    }

    private var medals: [Medal] {
        var out: [Medal] = (collection?.badges ?? []).map {
            Medal(id: $0.id, title: $0.title, detail: $0.detail, systemImage: $0.systemImage,
                  progress: $0.achieved ? 1 : ($0.progress ?? 0))
        }
        let speed = (totals?.records.entry(.topSpeed)?.value ?? 0) * 3.6
        out.append(Medal(id: "speed", title: String(localized: "Tempoteufel"), detail: String(localized: "100 km/h erreichen"),
                         systemImage: "bolt.fill", progress: min(1, speed / 100)))
        let air = technique?.longestJump?.value ?? 0
        out.append(Medal(id: "hang", title: String(localized: "Flugzeit"), detail: String(localized: "1,0 s in der Luft"),
                         systemImage: "airplane", progress: min(1, air / 1.0)))
        let turns = technique?.days.map(\.turns).max() ?? 0
        out.append(Medal(id: "carve", title: String(localized: "Carving-Maschine"), detail: String(localized: "300 Schwünge an einem Tag"),
                         systemImage: "point.topleft.down.to.point.bottomright.curvepath", progress: min(1, Double(turns) / 300)))
        return out
    }

    var body: some View {
        let medals = medals
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Hol dir Gold")
                    .appText(.display)
                    .foregroundStyle(.white)
                Text("Bronze, Silber und Gold für Pisten, Tempo, Sprünge und Technik")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.m), GridItem(.flexible(), spacing: Spacing.m)], spacing: Spacing.m) {
                    ForEach(medals) { MedalTile(medal: $0) }
                }
                Text("\(medals.filter { $0.tier == 3 }.count) von \(medals.count) in Gold")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(Theme.marker)
            }
            .card(fill: Theme.ink)
            .accessibilityElement(children: .contain)
        .accessibilityIdentifier("badges.cabinet")
        }
    }
}

private struct MedalTile: View {
    let medal: BadgesPage.Medal
    @State private var flipped = false

    private var tierColor: Color {
        switch medal.tier {
        case 3: Color(hex: 0xE8B931)
        case 2: Color(hex: 0xC9CED6)
        case 1: Color(hex: 0xC27C4A)
        default: Color(hex: 0x3B342C)
        }
    }

    var body: some View {
        Button { withAnimation(Motion.bouncy) { flipped.toggle() } } label: {
            VStack(spacing: Spacing.s) {
                ZStack {
                    MedalShape(sides: medal.id.count % 3 + 5)
                        .fill(tierColor)
                        .overlay(MedalShape(sides: medal.id.count % 3 + 5).stroke(.white.opacity(0.85), lineWidth: 2))
                        .frame(width: 64, height: 64)
                    Image(systemName: medal.systemImage)
                        .font(.system(size: 24, weight: .black))
                        .foregroundStyle(medal.tier == 0 ? .white.opacity(0.4) : Theme.ink)
                }
                .rotation3DEffect(.degrees(flipped ? 360 : 0), axis: (x: 0, y: 1, z: 0))
                Text(medal.title)
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if flipped || medal.tier < 3 {
                    ProgressView(value: medal.progress)
                        .tint(medal.tier == 3 ? Theme.marker : Theme.cobalt)
                    Text(medal.detail)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(Spacing.m)
            .background(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).fill(.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1)))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(weight: .medium), trigger: flipped)
        .accessibilityElement(children: .combine)
    }
}

/// Vieleckige Medaille (Fünf-, Sechs- oder Siebeneck).
private struct MedalShape: Shape {
    let sides: Int

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        for k in 0..<sides {
            let a = Double(k) / Double(sides) * 2 * .pi - .pi / 2
            let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            k == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

extension CrewStore {
    /// Feste ID für deine eigene Karte, damit Freunde dich beim nächsten Import wiedererkennen.
    static var myID: UUID {
        let key = "crew.myID"
        if let s = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }
}

#Preview {
    ProfileView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
