import SwiftData
import SwiftUI

/// Berg: das Skigebiet in drei Unter-Tabs. Übersicht (was heute zählt: offen, Wetter, Lawinen, Heimweg, Freunde),
/// Pisten & Lifte (dein Fortschritt und deine Lifte mit Wartezeiten) und Navi (Route zu Lift oder Piste).
/// Der Pistenplan liegt auf „Heute“ neben der Karte.
struct MountainView: View {
    typealias Page = AppRouter.MountainPage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    /// Nur fertige Skitage, siehe `current`.
    @State private var totals: SeasonTotals?
    /// Zugeordnete Abfahrten des laufenden Skitags, je Startzeit.
    @State private var today: [Date: DayAnalyzer.FinishedRun] = [:]
    @State private var selection: MapSelection?
    /// Hier statt als `NavigationLink`: „Hierhin navigieren“ muss von der Restaurantseite ganz zurück zur Navi.
    @State private var showsRestaurants = false
    /// Ob das Skigebiets-Paket Webcams hat.
    @State private var hasWebcams = false

    private var page: Page { environment.router.mountainPage }

    /// Mit den Pisten von heute.
    private var current: SeasonTotals? {
        guard var t = totals, !today.isEmpty else { return totals }
        let counts = today.values.flatMap { Set($0.matches.compactMap(\.key)) }.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        t.collection = t.collection?.adding(today: counts)
        return t
    }

    private func updateToday() async {
        let tracking: TrackingService = environment.tracking
        guard tracking.isRecording, tracking.mode == .ski, let resort = environment.defaultResort else { today = [:]; return }
        let matches = await tracking.matchFinishedRuns(known: today, resort: resort)
        guard !Task.isCancelled else { return }
        // Verschiebt sich der Beginn einer Abfahrt nachträglich, soll die alte Fassung nicht doppelt zählen.
        let starts = Set(tracking.segments.filter { $0.kind == .run }.map(\.start))
        today = matches.filter { starts.contains($0.key) }
    }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            Group {
                if let resort = environment.defaultResort {
                    VStack(spacing: 0) {
                        TabHeader(title: String(localized: "Berg"), subtitle: resort.manifest.name,
                                  page: $router.mountainPage,
                                  pages: [(.overview, String(localized: "Übersicht"), "mountain.2.fill"),
                                          (.pistes, String(localized: "Pisten & Lifte"), "flag.checkered"),
                                          (.navigate, String(localized: "Navi"), "location.north.line.fill")],
                                  identifier: "mountain.tabs") {
                            SettingsButton(floating: true)
                        }
                        Group {
                            switch page {
                            case .overview: overview(resort)
                            case .pistes: PistesPage(resort: resort, totals: current) { selection = $0 }
                            case .navigate: NavigatePage(resort: resort, undriven: Set((current?.collection?.items ?? []).filter { !$0.driven }.map(\.key)))
                            }
                        }
                        .transition(.page)
                        .animation(Motion.enter, value: page)
                    }
                    .sheet(item: $selection) { item in
                        ElementDetailSheet(resort: resort, selection: item).presentationDetents([.medium, .large])
                    }
                } else {
                    PlaceholderView(title: "Keine Kartendaten", systemImage: "map",
                                    message: LocalizedStringKey(environment.resortError ?? "Das Skigebiets-Paket fehlt."))
                }
            }
            .background { AppBackground() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsRestaurants) { RestaurantsView { showsRestaurants = false } }
            .onAppear { hasWebcams = environment.defaultResort.map { !ResortLoader().webcams($0.id).isEmpty } ?? false }
            .task { await environment.status.refresh() }
            .task(id: days.map(\.id)) {
                let new = await SeasonTotals.compute(days: days, environment: environment)
                if !Task.isCancelled { totals = new }
            }
            .task(id: environment.tracking.segments.dropLast().last { $0.kind == .run }?.end) { await updateToday() }
        }
        .accessibilityIdentifier("mountain.screen")
    }

    // MARK: Übersicht

    private func overview(_ resort: Resort) -> some View {
        PageScroll {
            ResortStatusCard(resort: resort)
            WayHomeRow()
            if environment.weather.isAvailable { WeatherCard() }
            AvalancheRow()
            VStack(spacing: 0) {
                if hasWebcams {
                    NavigationLink { WebcamsView() } label: {
                        LinkRow(title: "Webcams", detail: "Wie es oben gerade aussieht", systemImage: "camera.fill")
                    }
                    .accessibilityIdentifier("mountain.webcams")
                    Divider().overlay(Theme.stroke)
                }
                if !environment.restaurants.isEmpty {
                    Button { showsRestaurants = true } label: {
                        LinkRow(title: "Restaurants", detail: "Speisekarten, Zeiten und wo Après-Ski ist", systemImage: "fork.knife")
                    }
                    .accessibilityIdentifier("mountain.restaurants")
                    Divider().overlay(Theme.stroke)
                }
                NavigationLink { LearnView() } label: {
                    LinkRow(title: "Snowboard lernen", detail: "Für den ersten Tag: Übungen mit Animation", systemImage: "figure.snowboarding")
                }
                .accessibilityIdentifier("mountain.learn")
                Divider().overlay(Theme.stroke)
                NavigationLink { CoachView() } label: {
                    LinkRow(title: "KI-Technikanalyse", detail: "Filmen und Tipps zu deiner Technik bekommen", systemImage: "video.fill")
                }
                .accessibilityIdentifier("mountain.coach")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.m)
            .background { StickerShape(raised: false) }
            if let pin = environment.friendsOnMountain.first {
                Button { environment.router.tab = .today } label: {
                    HStack {
                        FriendRow(pin: pin)
                        Image(systemName: "map.fill").font(.footnote.weight(.bold)).foregroundStyle(Theme.ink)
                    }
                    .card(padding: Spacing.m)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("mountain.friend")
            }
            Button {
                environment.router.mapMode = .plan
                environment.router.tab = .today
            } label: { Label("Pistenplan öffnen", systemImage: "map") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("mountain.plan")
        }
        .onAppear { environment.crew.startLive(); environment.compass.start() }
        .onDisappear { environment.crew.stopLive(); environment.compass.stop() }
        .task(id: environment.compass.location) { await environment.updateWayHome(location: environment.ownLocation) }
    }
}

// MARK: - Pisten (P1)

/// Pisten: Fortschritt über alle Winter, die nächste Piste in deiner Nähe und alle zum Abhaken.
/// Lifte: wie oft du welchen genommen hast und wie lange du angestanden bist.
private struct PistesPage: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let totals: SeasonTotals?
    let onSelect: (MapSelection) -> Void
    @State private var level: PisteCollection.Level = .blue
    @State private var showsLifts = false
    /// Schnellste noch fehlende Piste nach Fahrzeit, nicht nach Luftlinie.
    @State private var next: (item: PisteCollection.Item, time: TimeInterval)?

    var body: some View {
        PageScroll {
            if let collection = totals?.collection, let totals {
                GroupPicker(selection: $showsLifts, options: [(false, String(localized: "Pisten")), (true, String(localized: "Lifte"))])
                    .accessibilityIdentifier("pistes.group")
                if showsLifts { lifts(totals) } else {
                progressCard(collection)
                    .task(id: nextKey(collection)) { await findNext(collection) }
                nextPiste(collection)
                VStack(spacing: 0) {
                    NavigationLink { CollectionMapView(resort: resort, collection: collection) } label: {
                        LinkRow(title: "Fortschritt auf der Karte", systemImage: "map.fill")
                    }
                    .accessibilityIdentifier("pistes.map")
                    Divider().overlay(Theme.stroke)
                    NavigationLink { PisteCompareView(resort: resort) } label: {
                        LinkRow(title: "Pisten vergleichen", systemImage: "chart.bar.xaxis")
                    }
                    .accessibilityIdentifier("pistes.compare")
                    Divider().overlay(Theme.stroke)
                    NavigationLink { CrewRatingsView(resort: resort, undriven: Set(collection.items.filter { !$0.driven }.map(\.key))) } label: {
                        LinkRow(title: "Bewertungen und Tipps", systemImage: "star.fill")
                    }
                    .accessibilityIdentifier("pistes.ratings")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Spacing.m)
                .background { StickerShape(raised: false) }
                SectionTitle(title: "Alle Pisten")
                let levels = collection.levels.map(\.level)
                GroupPicker(selection: $level, options: levels.map { ($0, $0.title) })
                checklist(collection.items(levels.contains(level) ? level : levels.first ?? .blue), totals: totals)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
    }

    @ViewBuilder
    private func lifts(_ t: SeasonTotals) -> some View {
        if t.waits.liftRides > 0, t.waits.total > 0 {
            NavigationLink { WaitTimesView(waits: t.waits, resort: resort) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Insgesamt angestanden").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                        BigNumber(formatted: Format.hoursMinutes(t.waits.total), style: .metric)
                        Text("bei \(t.waits.liftRides) Liftfahrten").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.textTertiary)
                }
                .card()
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("stats.waits")
        }
        let rows = t.records.lifts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        if rows.isEmpty {
            DoodleEmptyState(doodle: .gondola, title: "Noch keine Liftfahrt",
                             message: "Nach dem ersten Lift steht er hier, mit Anzahl und Wartezeit.", blob: Theme.violetSoft)
        } else {
            let maxCount = rows.map(\.value).max() ?? 1
            VStack(spacing: 0) {
                ForEach(rows, id: \.key) { key, count in
                    Button {
                        if let lift = resort.lift(forGroup: key) { onSelect(.lift(lift)) }
                    } label: {
                        HStack(spacing: Spacing.m) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(resort.title(forGroup: key)).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                GeometryReader { geo in
                                    Capsule().fill(Theme.cobalt)
                                        .frame(width: max(6, geo.size.width * Double(count) / Double(maxCount)), height: 6)
                                }
                                .frame(height: 6)
                            }
                            Text("\(count)×").font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                        }
                        .padding(.vertical, Spacing.s)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: Spacing.m)
        }
    }

    private func progressCard(_ c: PisteCollection) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("\(c.drivenCount) von \(c.items.count)").appText(.title).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    Text("Pisten mit Nummer gefahren").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                PercentRing(progress: c.progress, size: 88, lineWidth: 11)
            }
            HStack(alignment: .firstTextBaseline) {
                if let next = c.nextMilestone {
                    Text("noch \(next.missing) bis \(Int(next.target * 100)) %")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, Spacing.s).padding(.vertical, 4)
                        .background(Capsule().fill(Theme.marker))
                        .accessibilityIdentifier("pistes.milestone")
                }
            }
            ColorBars(items: c.levels.map { .init(id: $0.level.rawValue, done: $0.done, total: $0.total, color: $0.level.color) })
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pistes.progress")
    }

    /// Eigener Standort im Skigebiet, sonst die Idalp.
    private var here: GeoPoint? {
        environment.compass.location.flatMap { resort.manifest.contains($0) ? $0 : nil }
            ?? resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last
    }

    /// Neu suchen, wenn sich der Ort um rund 200 m, das Können oder der Stand der Pisten ändert.
    private struct NextKey: Hashable {
        var latitude, longitude: Int
        var ability: SkiNetwork.Ability
        var closed: Set<String>
        var driven: Int
    }

    private func nextKey(_ c: PisteCollection) -> NextKey {
        NextKey(latitude: Int(((here?.latitude ?? 0) * 500).rounded()), longitude: Int(((here?.longitude ?? 0) * 350).rounded()),
                ability: environment.navigation.ability, closed: environment.status.fresh?.closedGroups ?? [], driven: c.drivenCount)
    }

    private func findNext(_ c: PisteCollection) async {
        guard let here else { return }
        let missing = c.items.filter { !$0.driven }
        let tour = await environment.navigation.planTour(over: Set(missing.map(\.key)), from: here, resort: resort, maxTime: 6 * 3600, maxCount: 1)
        guard !Task.isCancelled else { return }
        next = tour.flatMap { t in missing.first { $0.key == t.keys.first }.map { ($0, t.timeToFirst) } }
    }

    @ViewBuilder
    private func nextPiste(_ c: PisteCollection) -> some View {
        if let next, !next.item.driven {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "flag.fill").font(.footnote.weight(.bold))
                    Text("Schnellste neue Piste").appText(.eyebrow)
                }
                .foregroundStyle(.white)
                HStack(spacing: Spacing.m) {
                    PisteDot(color: next.item.difficulty.mapColor, size: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.item.title).font(.title3.weight(.heavy)).foregroundStyle(.white)
                        Text("in etwa \(max(1, Int((next.time / 60).rounded()))) min dort, ohne Anstehen").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    }
                    Spacer()
                }
                HStack(spacing: Spacing.s) {
                    Button {
                        environment.router.plan(to: .group(next.item.key))
                    } label: {
                        Label("Hinführen", systemImage: "location.north.line.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.marker))
                    .accessibilityIdentifier("pistes.navigateNext")
                    Button {
                        if let p = resort.piste(forGroup: next.item.key) { onSelect(.piste(p)) }
                    } label: {
                        Label("Details", systemImage: "info.circle")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                Button {
                    NavigatePage.pendingTourHours = 2
                    environment.router.mountainPage = .navigate
                } label: {
                    Label("Runde über mehrere neue Pisten", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pistes.tour")
            }
            .card(fill: Theme.violet)
            .overlay(alignment: .topTrailing) {
                Doodle(kind: .peakFlag, size: 56, ink: Theme.ink, blob: Theme.marker, tilt: 10)
                    .offset(x: -Spacing.l, y: -Spacing.l)
            }
        }
    }

    private func checklist(_ items: [PisteCollection.Item], totals: SeasonTotals) -> some View {
        let closed = environment.status.fresh?.closedGroups ?? [], ratings = environment.ratings.book.ratings
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: Spacing.s)], spacing: Spacing.s) {
            ForEach(items) { item in
                let isClosed = closed.contains(item.key), stars = ratings[item.key]?.stars
                Button {
                    if let p = resort.piste(forGroup: item.key) { onSelect(.piste(p)) }
                } label: {
                    VStack(spacing: 2) {
                        Text(item.ref)
                            .font(.system(.headline, weight: .heavy).width(.expanded))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Group {
                            if item.driven, let stars {
                                HStack(spacing: 1) { Text("\(stars)"); Image(systemName: "star.fill") }
                            } else if isClosed, !item.driven {
                                Text("zu")
                            } else {
                                Image(systemName: item.driven ? "checkmark" : "circle.dashed")
                            }
                        }
                        .font(.caption.weight(.heavy)).monospacedDigit()
                    }
                    .foregroundStyle(item.driven ? Theme.onFill(item.difficulty.mapColor) : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
                        .fill(item.driven ? item.difficulty.mapColor : Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
                            .strokeBorder(item.driven ? Theme.outline : Theme.stroke, lineWidth: 1.5)))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(([item.title, item.driven ? String(localized: "gefahren") : String(localized: "noch nicht gefahren")]
                    + (item.driven ? stars.map { [RatingText.stars(Double($0))] } ?? [] : []) + (isClosed ? [String(localized: "heute geschlossen")] : [])).joined(separator: ", "))
            }
        }
    }
}

/// Zeile einer Gruppe, die zu einer eigenen Seite führt.
private struct LinkRow: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let systemImage: String

    var body: some View {
        HStack(spacing: Spacing.m) {
            IconBadge(systemImage: systemImage, tint: Theme.accent, size: 32)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.textSecondary) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, detail == nil ? 0 : Spacing.s)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.textTertiary)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

// MARK: - Navi (P4)

/// Start und Ziel wählen (Lift, Piste oder Hütte), Können wählen, Route ansehen und starten. Die Führung läuft auf „Heute“.
struct NavigatePage: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    /// Pisten mit Nummer, die noch fehlen (für die Runde).
    let undriven: Set<String>
    @State private var query = ""
    @State private var list = ListKind.lifts
    @State private var known = Destinations()
    @FocusState private var searching: Bool
    @State private var goal: NavigationService.Goal?
    @State private var route: SkiRoute?
    @State private var planning = false
    @State private var failed = false
    @State private var failedTour = false
    /// Name des Ziels, zu dem es keinen Weg gibt.
    @State private var failedGoal: String?
    @State private var choosingStart = false
    /// Runde über neue Pisten, die ein anderer Bildschirm vorgibt (Stunden).
    static var pendingTourHours: Int?

    private enum ListKind: Hashable { case lifts, pistes, huts }

    private struct Destination: Identifiable {
        var id: String
        var goal: NavigationService.Goal
        var title: String
        /// Pistenfarbe; nil = Symbol.
        var piste: Color?
        var systemImage = "cablecar.fill"
    }

    /// Eigener Standort, wenn er im Skigebiet liegt.
    private var here: GeoPoint? {
        environment.compass.location.flatMap { resort.manifest.contains($0) ? $0 : nil }
    }

    /// Selbst gewählter Start, sonst der eigene Standort, sonst die Idalp.
    private var start: (point: GeoPoint, isHere: Bool) {
        if let origin = environment.navigation.origin { return (origin.point, false) }
        if let here { return (here, true) }
        let fallback = resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last ?? resort.lifts.first?.line.last
            ?? GeoPoint(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0])
        return (fallback, false)
    }

    /// Alle Ziele, einmal beim Öffnen sortiert: Die Seite zeichnet sich mit jeder neuen Position neu.
    private struct Destinations {
        var lifts: [Destination] = []
        var pistes: [Destination] = []
        var huts: [Destination] = []
        var all: [Destination] { lifts + huts + pistes }

        init() {}

        @MainActor init(resort: Resort, places: [ResortPlace]) {
            var seen = Set<String>()
            lifts = resort.lifts.filter { seen.insert($0.groupKey).inserted }
                .map { Destination(id: $0.groupKey, goal: .group($0.groupKey), title: resort.title(forGroup: $0.groupKey)) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            pistes = resort.pistes.filter { !$0.isArea && $0.ref?.isEmpty == false && seen.insert($0.groupKey).inserted }
                .sorted { ($0.ref ?? "").localizedStandardCompare($1.ref ?? "") == .orderedAscending }
                .map { Destination(id: $0.groupKey, goal: .group($0.groupKey), title: $0.title, piste: $0.difficulty.mapColor) }
            huts = places.filter { $0.kind != .toilet }
                .map { Destination(id: $0.id, goal: .point($0.point, title: $0.title), title: $0.title, systemImage: $0.systemImage) }
        }
    }

    /// Mit Suchtext über alles, die besten Treffer zuerst, sonst nur die gewählte Liste.
    private var destinations: [Destination] {
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return GoalSearch.matches(known.all, query: query, title: \.title) }
        return switch list {
        case .lifts: known.lifts
        case .pistes: known.pistes
        case .huts: known.huts
        }
    }

    /// Die letzten Ziele, die es hier gibt.
    private var recent: [Destination] {
        let all = known.all
        return Array(environment.navigation.recentGoals.compactMap { key in all.first { $0.id == key || $0.title == key } }.prefix(3))
    }

    var body: some View {
        @Bindable var nav = environment.navigation
        PageScroll(spacing: Spacing.m) {
            if environment.navigation.isActive {
                Banner(text: String(localized: "Navigation läuft: \(environment.navigation.route?.goalTitle ?? "")"),
                       systemImage: "location.north.line.fill", tint: Theme.accentText)
            }
            // Woher und wie schwer: gilt für alles darunter
            VStack(spacing: Spacing.s) {
                HStack(spacing: 0) {
                    Button { choosingStart = true } label: {
                        HStack(spacing: Spacing.m) {
                            Image(systemName: start.isHere ? "location.fill" : "mappin").foregroundStyle(Theme.accentText).frame(width: 20)
                            Text("Start").foregroundStyle(Theme.textSecondary)
                            Text(startTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                            Spacer(minLength: 0)
                        }
                        .font(.subheadline.weight(.bold))
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Startort ändern")
                    .accessibilityIdentifier("navigate.origin")
                    Button { nav.speaks.toggle() } label: {
                        Image(systemName: nav.speaks ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(nav.speaks ? Theme.accentText : Theme.textTertiary)
                            .frame(width: 52, height: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ansagen sprechen")
                    .accessibilityValue(nav.speaks ? "an" : "aus")
                    .accessibilityIdentifier("navigate.voice")
                }
                GroupPicker(selection: $nav.ability, options: [(.easy, String(localized: "Nur blau")), (.intermediate, String(localized: "Bis rot")),
                                                               (.expert, String(localized: "Alle"))])
                    .accessibilityIdentifier("navigate.ability")
            }
            .padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.m)
            .background { StickerShape(raised: false) }
            // Unterwegs zählt, wo man wirklich ist: Sonst schickte die Führung einen von einem fremden Ort los.
            if environment.navigation.origin != nil, here != nil {
                Text("Nach „Los geht's“ führt die Navi ab deinem Standort.")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            if let route, let goal {
                RoutePreview(resort: resort, route: route, goalKey: { if case .group(let key) = goal { key } else { nil } }(), startsHere: start.isHere) {
                    environment.navigation.start(route, goal: goal, at: start.isHere ? start.point : nil)
                    environment.router.tab = .today
                } onClose: {
                    withAnimation(Motion.enter) { self.route = nil; self.goal = nil }
                }
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
                    TextField("Lift, Piste oder Hütte suchen", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searching)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("navigate.search")
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary).frame(width: 44, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Suche löschen")
                        .accessibilityIdentifier("navigate.search.clear")
                    }
                }
                .padding(Spacing.m)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
                if failed {
                    Banner(text: failedTour ? String(localized: "In dieser Zeit geht sich keine neue Piste aus. Probier mehr Zeit oder ein anderes Können.")
                           : failedGoal.map { String(localized: "Kein Weg zu „\($0)“ gefunden. Probier ein anderes Können.") }
                           ?? String(localized: "Kein Weg gefunden. Probier ein anderes Können."), systemImage: "exclamationmark.triangle", tint: Theme.danger)
                }
                if query.isEmpty, !recent.isEmpty {
                    SectionTitle(title: "Zuletzt")
                    goalList(recent, identifier: "navigate.recent")
                }
                if query.isEmpty, !environment.places.isEmpty {
                    HStack(spacing: Spacing.s) {
                        nearest(.hut, "Nächste Hütte", "fork.knife")
                        nearest(.toilet, "Nächstes WC", "toilet.fill")
                    }
                }
                if query.isEmpty, !undriven.isEmpty { tourCard }
                if query.isEmpty {
                    GroupPicker(selection: $list, options: [(.lifts, String(localized: "Lifte")), (.pistes, String(localized: "Pisten"))]
                        + (known.huts.isEmpty ? [] : [(.huts, String(localized: "Hütten"))]))
                        .accessibilityIdentifier("navigate.list")
                }
                let found = destinations
                if found.isEmpty, !query.isEmpty {
                    Text("Nichts gefunden. Suche nach einer Nummer („11“, „B2“) oder einem Namen.")
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("navigate.search.empty")
                } else if !found.isEmpty {   // leer nur im ersten Augenblick, bevor sortiert ist
                    goalList(found, identifier: "navigate.goal")
                }
            }
        }
        .onAppear {
            environment.compass.start()
            if let hours = Self.pendingTourHours { Self.pendingTourHours = nil; planTour(hours: hours) }
        }
        .onDisappear { environment.compass.stop() }
        // Ziel, das ein anderer Bildschirm vorgibt (nächste Piste, etwas auf der Karte Angetipptes)
        .onChange(of: environment.router.plannedGoal, initial: true) { _, new in
            guard let new else { return }
            environment.router.plannedGoal = nil
            plan(to: new)
        }
        .onChange(of: environment.navigation.ability) { if let goal { plan(to: goal) } }
        .onChange(of: environment.navigation.origin) { if let goal { plan(to: goal) } }
        .task(id: environment.places.count) { known = Destinations(resort: resort, places: environment.places) }
        .sheet(isPresented: $choosingStart) { StartPicker(resort: resort, isHereUsable: here != nil) }
    }

    /// Ziele untereinander in einer Tafel.
    private func goalList(_ goals: [Destination], identifier: String) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(goals) { d in
                if d.id != goals.first?.id { Divider().overlay(Theme.stroke) }
                Button {
                    searching = false
                    plan(to: d.goal)
                } label: {
                    HStack(spacing: Spacing.m) {
                        if let color = d.piste {
                            PisteDot(color: color, size: 16).frame(width: 30)
                        } else {
                            Image(systemName: d.systemImage).font(.footnote.weight(.bold)).foregroundStyle(Theme.accentText)
                                .frame(width: 30, height: 30).background(Circle().fill(Theme.cobaltSoft))
                        }
                        Text(d.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Spacer(minLength: 0)
                        if let state = environment.status.fresh?.state(forGroup: d.id), state != .open {
                            Text(StatusText.title(state)).font(.caption.weight(.semibold)).foregroundStyle(Theme.danger)
                        }
                        if planning && goal == d.goal { ProgressView() } else {
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(identifier).\(d.id)")
            }
        }
        .padding(.horizontal, Spacing.m)
        .background { StickerShape(raised: false) }
    }

    private var startTitle: String {
        if let origin = environment.navigation.origin { return origin.title }
        return start.isHere ? String(localized: "Mein Standort") : String(localized: "Idalp")
    }

    /// So viele neue Pisten wie möglich in 1 bis 3 Stunden.
    private var tourCard: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label("Runde über neue Pisten", systemImage: "flag.fill").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            HStack(spacing: Spacing.s) {
                ForEach(1...3, id: \.self) { hours in
                    Button { planTour(hours: hours) } label: { Text("\(hours) h").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityLabel(hours == 1 ? "Runde für 1 Stunde" : "Runde für \(hours) Stunden")
                        .accessibilityIdentifier("navigate.tour.\(hours)")
                }
            }
            .disabled(planning)
            Text("Reine Fahrzeit, ohne Anstehen.")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
        }
        .card(padding: Spacing.m)
        .accessibilityElement(children: .contain)
    }

    private func planTour(hours: Int) {
        planning = true
        failed = false
        failedTour = false
        goal = nil
        let from = start.point
        Task {
            // Von hier aus gilt der Betriebsschluss, bei einem selbst gewählten Start nicht (Planung für einen anderen Tag)
            var limits: PisteTour.Limits?
            if start.isHere {
                await environment.updateWayHome(location: from)
                limits = environment.wayHome.tourLimits(hours: environment.status.hours, status: environment.status.status)
            }
            let tour = await environment.navigation.planTour(over: undriven, from: from, resort: resort, maxTime: Double(hours) * 3600, limits: limits)
            guard goal == nil else { return }   // inzwischen selbst ein Ziel angetippt
            if let tour { plan(to: .tour(tour.keys)) } else { planning = false; failed = true; failedTour = true }
        }
    }

    private func nearest(_ kind: ResortPlace.Kind, _ title: LocalizedStringKey, _ image: String) -> some View {
        Button {
            planning = true
            failed = false
            failedTour = false
            goal = nil
            Task {
                let found = await environment.navigation.nearest(of: environment.places.filter { $0.kind == kind }, from: start.point, resort: resort)
                guard goal == nil else { return }   // inzwischen selbst ein Ziel angetippt
                planning = false
                withAnimation(Motion.bouncy) { goal = found?.goal; route = found?.route; failed = found == nil; failedGoal = nil }
            }
        } label: {
            Label(title, systemImage: image).frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle())
        .disabled(planning)
        .accessibilityIdentifier("navigate.nearest.\(kind.rawValue)")
    }

    private func title(of goal: NavigationService.Goal) -> String? {
        switch goal {
        case .group(let key): resort.title(forGroup: key)
        case .point(_, let title): title
        case .tour: nil
        }
    }

    private func plan(to new: NavigationService.Goal) {
        goal = new
        planning = true
        failed = false
        failedTour = false
        let origin = environment.navigation.origin, from = start.point
        Task {
            let r = await environment.navigation.preview(to: new, from: from, resort: resort)
            guard goal == new, environment.navigation.origin == origin else { return }   // inzwischen anders gewählt
            planning = false
            withAnimation(Motion.bouncy) { route = r; failed = r == nil; failedGoal = title(of: new) }
            if r == nil { goal = nil }
        }
    }
}

/// Vorschau einer Route: Karte mit der Linie, Zusammenfassung und die Schritte wie bei Nieve.
private struct RoutePreview: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let route: SkiRoute
    let goalKey: String?
    /// Beginnt am eigenen Standort: Dann gelten Uhrzeit und Betriebsschluss.
    let startsHere: Bool
    let onStart: () -> Void
    let onClose: () -> Void
    /// Steilstes Stück je Pistenschritt, Prozent.
    @State private var steepest: [Int: Double] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ziel").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                    Text(route.goalTitle).appText(.title).foregroundStyle(Theme.textPrimary).lineLimit(2)
                }
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark") }
                    .buttonStyle(RoundIconButtonStyle(size: 36))
                    .accessibilityLabel("Andere Route")
            }
            if startsHere {
                TimelineView(.everyMinute) { context in
                    if let text = timetable(context.date)?.riskText {
                        Banner(text: text, systemImage: "clock.badge.exclamationmark", tint: Theme.danger)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("navigate.closing")
                    }
                }
            }
            Button(action: onStart) {
                Label("Los geht's", systemImage: "location.north.line.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("navigate.start")
            ResortMap(resort: resort, track: previewTrack, fitToTrack: true, embedded: true,
                      overlays: MapOverlays(route: route.line))
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            TileGrid(columns: 3) {
                StatTile(title: "Zeit", value: "\(Int((route.time / 60).rounded())) min", systemImage: "clock")
                StatTile(title: "Strecke", value: Format.distance(route.distance), systemImage: "ruler")
                StatTile(title: "Lifte", value: "\(route.liftCount)", systemImage: "cablecar")
            }
            VStack(spacing: 0) {
                ForEach(route.steps) { step in
                    RouteStepRow(step: step, resort: resort, steepest: steepest[step.index])
                    if step.index < route.steps.count - 1 { Divider().overlay(Theme.stroke) }
                }
                Divider().overlay(Theme.stroke)
                HStack(spacing: Spacing.m) {
                    Image(systemName: "flag.checkered").font(.headline.weight(.heavy)).frame(width: 36)
                    Text("Ankunft: \(route.goalTitle)").font(.subheadline.weight(.bold))
                    Spacer()
                    if startsHere {
                        TimelineView(.everyMinute) { context in
                            if let t = timetable(context.date) {
                                Text("ca. \(RouteTimetable.clock(t.arrival))").font(.subheadline.weight(.heavy)).monospacedDigit()
                                    .accessibilityIdentifier("navigate.arrival")
                            }
                        }
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.vertical, Spacing.m)
            }
            .card(padding: Spacing.m)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("navigate.preview")
        .task(id: route.line) {   // jede neue Route
            guard let terrain = environment.terrain(resortID: resort.id) else { return }
            let pistes = route.steps.filter { if case .piste = $0.kind { true } else { false } }.map { ($0.index, $0.line) }
            let new = await Task.detached(priority: .utility) {
                pistes.reduce(into: [Int: Double]()) { $0[$1.0] = PisteProfile.along($1.1, terrain: terrain)?.steepest }
            }.value
            if !Task.isCancelled { steepest = new }
        }
    }

    private func timetable(_ now: Date) -> RouteTimetable? {
        RouteTimetable(route: route, goalKey: goalKey, at: now, hours: environment.status.hours, status: environment.status.status)
    }

    private var previewTrack: MapTrack {
        let points = route.line.enumerated().map { i, p in
            TrackPoint(timestamp: Date(timeIntervalSinceReferenceDate: Double(i)), coordinate: p, altitude: 0, speed: 0, horizontalAccuracy: 5)
        }
        return MapTrack(points: points, segments: [], revision: points.count)
    }
}

/// Ein Schritt der Route: Symbol (Richtung oder Lift), Strecke groß, „Links auf Piste 14“.
struct RouteStepRow: View {
    let step: SkiRoute.Step
    let resort: Resort
    var highlighted = false
    /// Steilstes Stück in Prozent auf 100 m; nil = nicht zeigen.
    var steepest: Double?

    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: step.symbol)
                .font(.headline.weight(.heavy))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(step.kind == .lift ? Theme.marker : Theme.field))
            VStack(alignment: .leading, spacing: 2) {
                Text(step.instruction).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                HStack(spacing: Spacing.xs) {
                    if case .piste(let d) = step.kind { PisteDot(color: d.mapColor, size: 10) }
                    Text(step.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                }
                if let steepest {
                    Text("am steilsten \(Int(steepest.rounded())) %")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(PisteProfile.Steepness(gradient: steepest) == .steep ? Theme.textPrimary : Theme.textSecondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.distance(step.distance)).font(.subheadline.weight(.heavy)).monospacedDigit()
                Text("\(max(1, Int((step.time / 60).rounded()))) min").font(.caption2.weight(.semibold)).foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(Theme.textPrimary)
        }
        .padding(.vertical, Spacing.s)
        .background(highlighted ? Theme.markerSoft : .clear)
    }
}

extension SkiRoute.Step {
    var symbol: String {
        switch kind {
        case .lift: "cablecar.fill"
        case .walk: "figure.walk"
        case .piste:
            switch turn {
            case .left: "arrow.turn.up.left"
            case .right: "arrow.turn.up.right"
            case .straight: "arrow.up"
            }
        }
    }

    var instruction: String {
        switch kind {
        case .lift: String(localized: "Nimm den Lift")
        case .walk: String(localized: "Zu Fuß weiter")
        case .piste:
            switch turn {
            case .left: String(localized: "Links auf")
            case .right: String(localized: "Rechts auf")
            case .straight: String(localized: "Weiter auf")
            }
        }
    }
}

#Preview {
    MountainView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
