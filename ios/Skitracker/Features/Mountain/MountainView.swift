import SwiftData
import SwiftUI
import UIKit

/// Berg: das Skigebiet und was du dort schon kennst, in fünf Unter-Tabs. Übersicht (Landschaft mit
/// Wetter, Fortschritt, Pistenplan), Pisten (Fortschritt in Prozent, nächste offene Piste), Navi
/// (Route zu Lift oder Piste), Lifte (Wartezeiten, deine Lifte) und Plan (Pistenplan mit Standort).
struct MountainView: View {
    typealias Page = AppRouter.MountainPage

    @Environment(AppEnvironment.self) private var environment
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }, sort: \SkiDayRecord.startDate, order: .reverse)
    private var days: [SkiDayRecord]
    @State private var totals: SeasonTotals?
    @State private var selection: MapSelection?

    private var page: Page { environment.router.mountainPage }

    var body: some View {
        @Bindable var router = environment.router
        NavigationStack {
            Group {
                if let resort = environment.defaultResort {
                    VStack(spacing: 0) {
                        TabHeader(title: String(localized: "Berg"), subtitle: resort.manifest.name,
                                  doodle: router.mountainPage.doodle, doodleBlob: Theme.violetSoft, page: $router.mountainPage,
                                  pages: [(.overview, String(localized: "Übersicht"), "mountain.2.fill"),
                                          (.pistes, String(localized: "Pisten"), "flag.checkered"),
                                          (.navigate, String(localized: "Navi"), "location.north.line.fill"),
                                          (.lifts, String(localized: "Lifte"), "cablecar.fill"),
                                          (.plan, String(localized: "Plan"), "map.fill")],
                                  identifier: "mountain.tabs") {
                            SettingsButton(floating: true)
                        }
                        Group {
                            switch page {
                            case .overview: overview(resort)
                            case .pistes: PistesPage(resort: resort, totals: totals) { selection = $0 }
                            case .navigate: NavigatePage(resort: resort)
                            case .lifts: liftsPage(resort)
                            case .plan: PistePlanView(resortID: resort.id)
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
            .task(id: days.map(\.id)) { totals = SeasonTotals.compute(days: days, environment: environment) }
        }
        .accessibilityIdentifier("mountain.screen")
    }

    // MARK: Übersicht

    private func overview(_ resort: Resort) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(resort)
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if let totals { progressTiles(totals, resort) }
                    if let pin = environment.friendPins.first {
                        Button { environment.router.tab = .today } label: {
                            HStack(spacing: Spacing.m) {
                                AvatarSticker(initial: pin.initial, color: pin.color, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(pin.name) ist gerade am Berg").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                                    Text(pin.detail).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "map.fill").font(.footnote.weight(.heavy)).foregroundStyle(Theme.ink)
                            }
                            .card(padding: Spacing.m)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("mountain.friend")
                    }
                    PlanCard(resortID: resort.id)
                    if environment.weather.isAvailable { WeatherCard() }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, -Spacing.xxl)
                .padding(.bottom, Spacing.xxl * 2)
            }
        }
        .onAppear { environment.crew.startLive() }
        .onDisappear { environment.crew.stopLive() }
    }

    private func hero(_ resort: Resort) -> some View {
        AlpineScene(showRun: true, peaksTrailing: true)
            .frame(height: 300)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    StickerChip(text: subtitle(resort), systemImage: "snowflake", fill: .white)
                    if let w = environment.weather.weather {
                        StickerChip(text: "\(Int(w.valley.current.temperature.rounded()))° im Tal", systemImage: "thermometer.medium", fill: .white)
                        StickerChip(text: "\(Int(w.summit.current.temperature.rounded()))° am Berg", systemImage: "thermometer.snowflake", fill: Theme.marker)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.l)
            }
    }

    private func subtitle(_ resort: Resort) -> String {
        let pistes = Set(resort.pistes.filter { !$0.isArea }.map(\.groupKey)).count
        let lifts = Set(resort.lifts.map(\.groupKey)).count
        return String(localized: "\(pistes) Pisten · \(lifts) Lifte · offline")
    }

    private func progressTiles(_ t: SeasonTotals, _ resort: Resort) -> some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            if let collection = t.collection {
                Button {
                    environment.router.mountainPage = .pistes
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        PercentRing(progress: collection.progress, size: 64, lineWidth: 8)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Pisten").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                            Text("\(collection.drivenCount) von \(collection.items.count)")
                                .font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .card(radius: Radius.l)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("stats.collection")
            }
            if t.waits.liftRides > 0 {
                NavigationLink {
                    WaitTimesView(waits: t.waits, resort: resort)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        BigNumber(formatted: Format.duration(t.waits.total), style: .metric)
                            .frame(height: 64, alignment: .bottomLeading)
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Wartezeit").appText(.eyebrow).foregroundStyle(Theme.textSecondary)
                            Text("an \(t.waits.liftRides) Liftfahrten")
                                .font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                    .card(radius: Radius.l, fill: Theme.marker)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("stats.waits")
            }
        }
    }

    // MARK: Lifte

    private func liftsPage(_ resort: Resort) -> some View {
        PageScroll {
            if let t = totals {
                if t.waits.liftRides > 0 {
                    NavigationLink {
                        WaitTimesView(waits: t.waits, resort: resort)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: Spacing.xs) {
                                Text("Wartezeiten").appText(.eyebrow).foregroundStyle(Theme.ink.opacity(0.7))
                                BigNumber(formatted: Format.duration(t.waits.total), style: .metric)
                                Text("an \(t.waits.liftRides) Liftfahrten angestanden").font(.footnote.weight(.semibold))
                            }
                            Spacer()
                            Image(systemName: "hourglass").font(.system(size: 34, weight: .black))
                        }
                        .foregroundStyle(Theme.ink)
                        .card(fill: Theme.violetSoft)
                    }
                    .buttonStyle(.pressable)
                }
                let rows = t.records.lifts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
                SectionTitle(title: "Deine Lifte", systemImage: "cablecar.fill")
                if rows.isEmpty {
                    DoodleEmptyState(doodle: .gondola, title: "Noch keine Liftfahrt",
                                     message: "Nach dem ersten Lift steht er hier mit Zählstrich.", blob: Theme.violetSoft)
                } else {
                    let maxCount = rows.map(\.value).max() ?? 1
                    VStack(spacing: Spacing.s) {
                        ForEach(rows, id: \.key) { key, count in
                            Button {
                                if let lift = resort.lift(forGroup: key) { selection = .lift(lift) }
                            } label: {
                                HStack(spacing: Spacing.m) {
                                    Image(systemName: "cablecar.fill").font(.footnote.weight(.heavy)).foregroundStyle(Theme.ink)
                                        .frame(width: 30, height: 30)
                                        .background(Circle().fill(Theme.cobaltSoft))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(resort.title(forGroup: key)).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                        GeometryReader { geo in
                                            Capsule().fill(Theme.cobalt)
                                                .frame(width: max(6, geo.size.width * Double(count) / Double(maxCount)), height: 6)
                                        }
                                        .frame(height: 6)
                                    }
                                    Text("\(count)×").font(.subheadline.weight(.black)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                                }
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .card(padding: Spacing.m)
                }
            }
        }
    }
}

// MARK: - Pisten (P1)

/// Pisten-Fortschritt wie bei Nieve: großer Ring, „109 von 322 Pisten“, „noch 52 bis 50 %“, Balken je Farbe,
/// die nächste offene Piste in deiner Nähe und alle Pisten zum Abhaken.
private struct PistesPage: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    let totals: SeasonTotals?
    let onSelect: (MapSelection) -> Void
    @State private var level: PisteCollection.Level = .blue

    var body: some View {
        PageScroll {
            if let collection = totals?.collection, let totals {
                progressCard(collection)
                nextPiste(collection)
                NavigationLink {
                    PisteCollectionView(collection: collection, records: totals.records)
                        .navigationTitle("Pisten-Sammlung")
                } label: {
                    Label("Sammlung und Abzeichen", systemImage: "seal.fill")
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("pistes.collection")
                let levels = collection.levels.map(\.level)
                GroupPicker(selection: $level, options: levels.map { ($0, $0.title) })
                checklist(collection.items(levels.contains(level) ? level : levels.first ?? .blue), totals: totals)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
    }

    private func progressCard(_ c: PisteCollection) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(resort.manifest.name).appText(.title).foregroundStyle(Theme.textPrimary).lineLimit(2)
                    Label("Österreich · Schweiz", systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                PercentRing(progress: c.progress, size: 88, lineWidth: 11)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(c.drivenCount)").font(.system(.title, weight: .black).width(.expanded)).foregroundStyle(Theme.textPrimary)
                Text("von \(c.items.count) Pisten").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textSecondary)
                Spacer()
                if let next = c.nextMilestone {
                    Text("noch \(next.missing) bis \(Int(next.target * 100)) %")
                        .font(.subheadline.weight(.heavy))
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

    @ViewBuilder
    private func nextPiste(_ c: PisteCollection) -> some View {
        let here = environment.compass.location.flatMap { resort.manifest.contains($0) ? $0 : nil }
            ?? resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last
        if let here, let next = c.nearestUndriven(to: here, resort: resort) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "flag.fill").font(.footnote.weight(.heavy))
                    Text("Nächste offene Piste").appText(.eyebrow)
                }
                .foregroundStyle(Color.white.opacity(0.75))
                HStack(spacing: Spacing.m) {
                    PisteDot(color: next.item.difficulty.mapColor, size: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.item.title).font(.title3.weight(.black)).foregroundStyle(.white)
                        Text("\(Format.distance(next.distance)) entfernt").font(.footnote.weight(.semibold)).foregroundStyle(Color.white.opacity(0.75))
                    }
                    Spacer()
                }
                HStack(spacing: Spacing.s) {
                    Button {
                        environment.router.mountainPage = .navigate
                        NavigatePage.pendingGoal = next.item.key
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
            }
            .card(fill: Theme.violet)
            .overlay(alignment: .topTrailing) {
                Doodle(kind: .peakFlag, size: 56, ink: Theme.ink, blob: Theme.marker, tilt: 10)
                    .offset(x: -Spacing.l, y: -Spacing.l)
            }
        }
    }

    private func checklist(_ items: [PisteCollection.Item], totals: SeasonTotals) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: Spacing.s)], spacing: Spacing.s) {
            ForEach(items) { item in
                Button {
                    if let p = resort.piste(forGroup: item.key) { onSelect(.piste(p)) }
                } label: {
                    VStack(spacing: 2) {
                        Text(item.ref)
                            .font(.system(.headline, weight: .black).width(.expanded))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Image(systemName: item.driven ? "checkmark" : "circle.dashed")
                            .font(.caption.weight(.black))
                    }
                    .foregroundStyle(item.driven ? .white : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
                        .fill(item.driven ? item.difficulty.mapColor : Theme.surface)
                        .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous)
                            .strokeBorder(item.driven ? Theme.outline : Theme.stroke, lineWidth: 1.5)))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(item.title), \(item.driven ? "gefahren" : "offen")")
            }
        }
    }
}

// MARK: - Navi (P4)

/// Ziel wählen (Lift oder Piste), Können wählen, Route ansehen und starten. Die Führung läuft auf „Heute“.
struct NavigatePage: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort
    @State private var query = ""
    @State private var goal: String?
    @State private var route: SkiRoute?
    @State private var planning = false
    @State private var failed = false
    /// Ziel, das ein anderer Bildschirm vorgibt (z. B. „Hinführen“ zur nächsten Piste).
    static var pendingGoal: String?

    private var start: (point: GeoPoint, isHere: Bool) {
        if let l = environment.compass.location, resort.manifest.contains(l) { return (l, true) }
        let fallback = resort.lifts.first { $0.groupKey == "lift:A1" }?.line.last ?? resort.lifts.first?.line.last
            ?? GeoPoint(latitude: resort.manifest.center[1], longitude: resort.manifest.center[0])
        return (fallback, false)
    }

    private var destinations: [(key: String, title: String, isLift: Bool, color: Color)] {
        var seen = Set<String>()
        var out: [(String, String, Bool, Color)] = []
        for l in resort.lifts.sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) where seen.insert(l.groupKey).inserted {
            out.append((l.groupKey, resort.title(forGroup: l.groupKey), true, Theme.lift))
        }
        for p in resort.pistes.filter({ !$0.isArea && $0.ref?.isEmpty == false })
            .sorted(by: { ($0.ref ?? "").localizedStandardCompare($1.ref ?? "") == .orderedAscending })
            where seen.insert(p.groupKey).inserted {
            out.append((p.groupKey, p.title, false, p.difficulty.mapColor))
        }
        guard !query.isEmpty else { return out }
        return out.filter { $0.1.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        @Bindable var nav = environment.navigation
        PageScroll(spacing: Spacing.m) {
            if environment.navigation.isActive {
                Banner(text: String(localized: "Navigation läuft: \(environment.navigation.route?.goalTitle ?? "")"),
                       systemImage: "location.north.line.fill", tint: Theme.accentText)
            }
            GroupPicker(selection: $nav.ability, options: [(.easy, String(localized: "Nur blau")), (.intermediate, String(localized: "Bis rot")),
                                                           (.expert, String(localized: "Alle"))])
                .accessibilityIdentifier("navigate.ability")
            Label(start.isHere ? String(localized: "Start: dein Standort") : String(localized: "Start: Idalp (du bist gerade nicht im Skigebiet)"),
                  systemImage: start.isHere ? "location.fill" : "mappin")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            if let route, let goal {
                RoutePreview(resort: resort, route: route) {
                    environment.navigation.start(route, goalKey: goal, at: start.isHere ? start.point : nil)
                    environment.router.tab = .today
                } onClose: {
                    withAnimation(Motion.enter) { self.route = nil; self.goal = nil }
                }
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
                    TextField("Lift oder Piste suchen", text: $query)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("navigate.search")
                }
                .padding(Spacing.m)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
                if failed {
                    Banner(text: String(localized: "Kein Weg gefunden. Probier ein anderes Können."), systemImage: "exclamationmark.triangle", tint: Theme.danger)
                }
                LazyVStack(spacing: Spacing.s) {
                    ForEach(destinations, id: \.key) { d in
                        Button { plan(to: d.key) } label: {
                            HStack(spacing: Spacing.m) {
                                if d.isLift {
                                    Image(systemName: "cablecar.fill").font(.footnote.weight(.heavy)).foregroundStyle(Theme.ink)
                                        .frame(width: 30, height: 30).background(Circle().fill(Theme.marker))
                                } else {
                                    PisteDot(color: d.color, size: 16).frame(width: 30)
                                }
                                Text(d.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                                Spacer()
                                if planning && goal == d.key { ProgressView() } else {
                                    Image(systemName: "chevron.right").font(.caption.weight(.heavy)).foregroundStyle(Theme.textTertiary)
                                }
                            }
                            .padding(.horizontal, Spacing.m)
                            .frame(height: 52)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1.5))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("navigate.goal.\(d.key)")
                    }
                }
            }
        }
        .onAppear {
            environment.compass.start()
            if let pending = Self.pendingGoal { Self.pendingGoal = nil; plan(to: pending) }
        }
        .onDisappear { environment.compass.stop() }
        .onChange(of: environment.navigation.ability) { if let goal { plan(to: goal) } }
    }

    private func plan(to key: String) {
        goal = key
        planning = true
        failed = false
        Task {
            let r = await environment.navigation.preview(to: key, from: start.point, resort: resort)
            planning = false
            withAnimation(Motion.bouncy) { route = r; failed = r == nil }
            if r == nil { goal = nil }
        }
    }
}

/// Vorschau einer Route: Karte mit der Linie, Zusammenfassung und die Schritte wie bei Nieve.
private struct RoutePreview: View {
    let resort: Resort
    let route: SkiRoute
    let onStart: () -> Void
    let onClose: () -> Void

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
                    RouteStepRow(step: step, resort: resort)
                    if step.index < route.steps.count - 1 { Divider().overlay(Theme.stroke) }
                }
                Divider().overlay(Theme.stroke)
                HStack(spacing: Spacing.m) {
                    Image(systemName: "flag.checkered").font(.headline.weight(.black)).frame(width: 36)
                    Text("Ankunft: \(route.goalTitle)").font(.subheadline.weight(.heavy))
                    Spacer()
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(.vertical, Spacing.m)
            }
            .card(padding: Spacing.m)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("navigate.preview")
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

    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: step.symbol)
                .font(.headline.weight(.black))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(step.kind == .lift ? Theme.marker : Theme.field))
            VStack(alignment: .leading, spacing: 2) {
                Text(step.instruction).font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                HStack(spacing: Spacing.xs) {
                    if case .piste(let d) = step.kind { PisteDot(color: d.mapColor, size: 10) }
                    Text(step.title).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.distance(step.distance)).font(.subheadline.weight(.black)).monospacedDigit()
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

/// Vorschau des Pistenplans; führt zum zoombaren Plan mit Standort.
private struct PlanCard: View {
    let resortID: String
    @State private var thumbnail: UIImage?

    var body: some View {
        NavigationLink {
            PistePlanView(resortID: resortID)
                .navigationTitle("Pistenplan")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Group {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Theme.field
                    }
                }
                .frame(height: 176)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Radius.l - Spacing.s, style: .continuous))
                HStack {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("Pistenplan").font(.headline.weight(.heavy)).foregroundStyle(Theme.textPrimary)
                        Text("Zoombar, mit deinem Standort und deiner Crew")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(Theme.marker)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.ink))
                }
                .padding(.horizontal, Spacing.xs)
            }
            .card(padding: Spacing.s, radius: Radius.l)
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("mountain.plan")
        .task(id: resortID) {
            guard thumbnail == nil,
                  let url = Bundle.main.url(forResource: "\(resortID).pistenplan", withExtension: "jpg"),
                  let image = UIImage(contentsOfFile: url.path) else { return }
            let width: CGFloat = 900
            let size = CGSize(width: width, height: width * image.size.height / max(image.size.width, 1))
            thumbnail = await image.byPreparingThumbnail(ofSize: size)
        }
    }
}

#Preview {
    MountainView()
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
