import SwiftData
import SwiftUI

/// Detailblatt für eine angetippte Piste oder einen Lift: ob und wie oft du schon gefahren bist,
/// deine Zeiten, alle Daten der ganzen Piste bzw. Bahn und deine Fahrten (führen zum Tag).
struct ElementDetailSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<SkiDayRecord> { !$0.isActive && $0.trackingMode == "ski" }) private var days: [SkiDayRecord]
    let resort: Resort
    let selection: MapSelection
    /// Im Höhenprofil gewählte Stelle, für die Karte dahinter.
    var marker: Binding<GeoPoint?> = .constant(nil)
    /// Liegt schon über der Karte, auf der die Piste markiert ist.
    var isOverMap = false
    @State private var stats: ElementStats?
    @State private var video: PisteVideo?
    /// Sonnenzeiten der Piste heute (nur Pisten).
    @State private var sunDay: SunDay?
    /// Höhenprofile der Piste; leer bei Liften und kurzen Verbindungsstummeln.
    @State private var profiles: [PisteProfile]?

    /// Wie viele Fahrten die Liste zeigt.
    private static let rideLimit = 30

    var body: some View {
        let facts = facts
        NavigationStack {
            List {
                Section {
                } header: {
                    VStack(spacing: Spacing.l) {
                        ElementHeroCard(selection: selection, stats: stats, facts: facts, sunDay: sunDay, rating: environment.crewRatings.summary(for: key))
                        actions
                        if let video { PisteVideoCard(video: video).id(video) }
                    }
                    .heroHeader()
                }
                Group {
                    todayStatus
                    if case .piste(let p) = selection { PisteRatingSection(piste: p) }
                    connections
                    if let profiles, !profiles.isEmpty { PisteProfileSection(profiles: profiles, marker: marker) }
                    if let sunDay { SunSection(day: sunDay) }
                    switch selection {
                    case .piste(let p): piste(p, facts)
                    case .lift(let l): lift(l, facts)
                    }
                    if let stats, !stats.rides.isEmpty {
                        if stats.isLift { yourLiftStats(stats) } else { yourPisteStats(stats) }
                        rides(stats)
                    }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let day = days.first(where: { $0.id == id }) { DayDetailView(day: day) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .task(id: selection.id) {
                stats = compute()
                if case .piste(let p) = selection {
                    video = ResortLoader().videos(resort.id)?.video(forPisteGroup: p.groupKey)
                } else {
                    video = nil
                }
            }
            .task(id: selection.id) {
                guard case .piste(let p) = selection else { profiles = []; return }
                let ways = resort.pistes.filter { $0.groupKey == p.groupKey }, terrain = environment.terrain(resortID: resort.id)
                let new = await Task.detached(priority: .userInitiated) { PisteProfile.all(for: ways, terrain: terrain) }.value
                if !Task.isCancelled { profiles = new }
            }
            .task { await environment.status.refresh() }
            .task { await environment.navigation.prepare(resort: resort) }
            // Zur Karte oder zur Navi: Auch ein Blatt, das unter einem zweiten liegt, macht den Weg frei.
            .onChange(of: environment.router.tab) { dismiss() }
            .task(id: selection.id) {
                guard case .piste(let p) = selection else { sunDay = nil; return }
                sunDay = await environment.sun.today(forGroup: p.groupKey)
            }
        }
        .accessibilityIdentifier("map.detail")
    }

    /// Zur Karte und zur Navi. Hinführen nur, wo es geht: im Skigebiet.
    @ViewBuilder
    private var actions: some View {
        let guides = environment.ownLocation.map(resort.manifest.contains) ?? false
        if guides || !isOverMap {
            HStack(alignment: .top, spacing: Spacing.m) {
                if guides { GuideButton(goal: .group(key), name: title) { dismiss() } }
                if !isOverMap {
                    Button {
                        dismiss()
                        environment.router.showOnMap(selection)
                    } label: { StickerButtonLabel(title: "Auf der Karte", systemImage: "map.fill") }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("map.detail.showOnMap")
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var title: String {
        switch selection {
        case .piste(let p): p.title
        case .lift(let l): l.title
        }
    }

    private var key: String {
        switch selection {
        case .piste(let p): p.groupKey
        case .lift(let l): l.groupKey
        }
    }

    private var facts: ElementFacts {
        switch selection {
        case .piste(let p): resort.facts(forPisteGroup: p.groupKey)
        case .lift(let l): resort.facts(forLiftGroup: l.groupKey)
        }
    }

    // MARK: Heute offen?

    /// Offen oder zu laut Skigebiet, beim Lift mit Betriebszeit. Ohne frischen Stand steht hier nichts.
    @ViewBuilder
    private var todayStatus: some View {
        if let s = environment.status.fresh, let state = s.state(forGroup: key) {
            Section {
                LabeledContent {
                    if let h = s.lifts[key]?.hours, state != .closed {
                        Text("\(StatusText.clock(h.opens))–\(StatusText.clock(h.closes))").monospacedDigit()
                    }
                } label: {
                    Label {
                        Text(state == .open ? "Heute offen" : state == .partly ? "Heute teilweise offen" : "Heute geschlossen").fontWeight(.semibold)
                    } icon: {
                        Image(systemName: state == .closed ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(state == .closed ? Theme.danger : Theme.success)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("map.detail.today")
            } footer: {
                Text("\(StatusText.asOf(s.asOf)) · \(ResortStatus.source)")
            }
        }
    }

    // MARK: Wie es weitergeht

    /// Beim Lift die Pisten ab der Bergstation, bei der Piste die Lifte, die zu ihr führen.
    @ViewBuilder
    private var connections: some View {
        let closed = environment.status.fresh?.closedGroups ?? []
        switch selection {
        case .lift(let l):
            if let exits = environment.navigation.exits?[lift: l.groupKey], !exits.isEmpty {
                Section("Pisten ab der Bergstation") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: Spacing.s, alignment: .leading)], alignment: .leading, spacing: Spacing.s) {
                        ForEach(exits) { PisteNumber(ref: $0.ref, difficulty: $0.difficulty, isClosed: closed.contains($0.key)) }
                    }
                    .padding(.vertical, Spacing.xs)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("map.detail.exits")
                }
            }
        case .piste(let p):
            let lifts = (environment.navigation.exits?.lifts(toPiste: p.groupKey) ?? []).filter { resort.lift(forGroup: $0)?.kind != .magicCarpet }
            if !lifts.isEmpty {
                Section("Lifte zu dieser Piste") {
                    ForEach(lifts.prefix(4), id: \.self) { key in
                        LabeledContent {
                            if closed.contains(key) { Text("heute zu").fontWeight(.semibold).foregroundStyle(Theme.danger) }
                        } label: {
                            Label(resort.title(forGroup: key), systemImage: "cablecar.fill")
                        }
                    }
                    .accessibilityIdentifier("map.detail.lifts")
                }
            }
        }
    }

    // MARK: Daten der Piste bzw. des Lifts

    @ViewBuilder
    private func piste(_ p: Piste, _ f: ElementFacts) -> some View {
        Section("Die Piste") {
            LabeledContent {
                HStack(spacing: Spacing.s) {
                    PisteDot(color: p.difficulty.mapColor)
                    Text(p.difficulty.title)
                }
            } label: {
                Text([p.ref.map { "Nr. \($0)" }, p.name.flatMap { $0 == p.ref ? nil : $0 },
                      p.isConnection ? "Skiweg / Verbindung" : nil].compactMap { $0 }.joined(separator: " · "))
            }
            StatGroup(title: "Strecke", systemImage: "ruler") {
                if f.length > 0 {
                    StatCell(title: "Länge", value: Format.distance(f.length))
                        .accessibilityIdentifier("map.detail.length")
                }
                if let t = f.estimatedRunTime {
                    StatCell(title: "Fahrzeit", value: "ca. \(Format.duration(t))",
                             detail: "bei Ø \(Int((ElementFacts.typicalRunSpeed * 3.6).rounded())) km/h")
                }
                if f.sections > 1 { StatCell(title: "Abschnitte", value: "\(f.sections)") }
            }
            StatGroup(title: "Gelände", systemImage: "mountain.2.fill") {
                if let top = f.top { StatCell(title: "Start", value: Format.altitude(top)) }
                if let bottom = f.bottom { StatCell(title: "Ziel", value: Format.altitude(bottom)) }
                if let drop = f.drop { StatCell(title: "Höhenunterschied", value: Format.altitude(drop)) }
                if let g = f.gradient { StatCell(title: "Ø Gefälle", value: Self.percent(g)) }
            }
        }
    }

    @ViewBuilder
    private func lift(_ l: Lift, _ f: ElementFacts) -> some View {
        Section("Der Lift") {
            LabeledContent(l.ref.map { "Nr. \($0)" } ?? "Typ", value: l.kind.title)
            StatGroup(title: "Strecke", systemImage: "ruler") {
                StatCell(title: "Länge", value: Format.distance(f.length))
                    .accessibilityIdentifier("map.detail.length")
                if let bottom = f.bottom { StatCell(title: "Tal", value: Format.altitude(bottom)) }
                if let top = f.top { StatCell(title: "Berg", value: Format.altitude(top)) }
                if let drop = f.drop { StatCell(title: "Höhenunterschied", value: Format.altitude(drop)) }
                if let g = f.gradient { StatCell(title: "Ø Steigung", value: Self.percent(g)) }
                if f.sections > 1 { StatCell(title: "Sektionen", value: "\(f.sections)") }
            }
            StatGroup(title: "Fahrt", systemImage: "cablecar.fill") {
                if let d = f.duration { StatCell(title: "Fahrzeit", value: Format.duration(d), detail: "laut Plan") }
                if let v = f.speed {
                    StatCell(title: "Tempo", value: Format.speed(v),
                             detail: "\(v.formatted(.number.precision(.fractionLength(1)))) m/s")
                }
                if let c = f.capacity { StatCell(title: "Kapazität", value: "\(Int(c))", detail: "Pers./h") }
            }
            if l.heated == true || l.bubble == true {
                LabeledContent("Ausstattung", value: [l.heated == true ? "Sitzheizung" : nil,
                                                       l.bubble == true ? "Wetterschutzhaube" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    // MARK: Deine Werte

    @ViewBuilder
    private func yourPisteStats(_ s: ElementStats) -> some View {
        Section("Deine Werte") {
            StatGroup(title: "Bestwerte", systemImage: "trophy.fill") {
                if let best = s.fastestTime { record("Schnellste Zeit", Format.duration(best.duration), best.start) }
                if let top = s.topSpeed { record("Höchsttempo", Format.speed(top.maxSpeed), top.start) }
                if let fast = s.fastestAverage { record("Bestes Ø-Tempo", Format.speed(fast.averageSpeed), fast.start) }
            }
            StatGroup(title: "Insgesamt", systemImage: "sum") {
                if let avg = s.averageTime { StatCell(title: "Ø Zeit", value: Format.duration(avg)) }
                StatCell(title: "Strecke", value: Format.distance(s.totalDistance))
                firstAndLast(s)
            }
        }
    }

    @ViewBuilder
    private func yourLiftStats(_ s: ElementStats) -> some View {
        Section("Deine Werte") {
            StatGroup(title: "Warten & Fahren", systemImage: "hourglass") {
                if let w = s.averageWait { StatCell(title: "Ø Wartezeit", value: Format.duration(w)) }
                if let w = s.longestWait, w > 0 { StatCell(title: "Längste Wartezeit", value: Format.duration(w)) }
                if let t = s.averageRideTime { StatCell(title: "Ø Fahrzeit", value: Format.duration(t)) }
            }
            StatGroup(title: "Insgesamt", systemImage: "sum") {
                StatCell(title: "Bergauf", value: Format.altitude(s.totalAscent))
                firstAndLast(s)
            }
        }
    }

    @ViewBuilder
    private func firstAndLast(_ s: ElementStats) -> some View {
        if let first = s.firstRide {
            StatCell(title: "Erste Fahrt", value: first.start.formatted(Self.dayFormat), detail: Self.time(first.start))
        }
        if let last = s.lastRide, s.count > 1 {
            StatCell(title: "Letzte Fahrt", value: last.start.formatted(Self.dayFormat), detail: Self.time(last.start))
        }
    }

    /// Bestwert in Gold mit Datum darunter.
    private func record(_ title: LocalizedStringKey, _ value: String, _ date: Date) -> some View {
        StatCell(title: title, value: value, detail: date.formatted(Self.dayFormat), highlight: Theme.record)
    }

    @ViewBuilder
    private func rides(_ stats: ElementStats) -> some View {
        Section {
            ForEach(stats.rides.prefix(Self.rideLimit)) { ride in
                NavigationLink(value: ride.dayID) {
                    ElementRideRow(ride: ride, isLift: stats.isLift, isBest: ride == stats.fastestTime && !stats.isLift)
                }
            }
        } header: {
            Text("Deine Fahrten")
        } footer: {
            if stats.count > Self.rideLimit {
                Text("Die letzten \(Self.rideLimit) von \(stats.count) Fahrten.")
            }
        }
        .accessibilityIdentifier("map.detail.rides")
    }

    /// „17. Jän. 2026“ – wie im Rest der App immer österreichisch.
    private static let dayFormat = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        .locale(Locale(identifier: "de_AT"))

    /// „10:08“
    private static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "de_AT")))
    }

    private static func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private func compute() -> ElementStats {
        let inputs = days.map { day in
            RecordBook.DayInput(id: day.id, date: day.startDate,
                                segments: environment.repository.segments(of: day), maxAltitude: day.maxAltitude)
        }
        return ElementStats(key: key, days: inputs)
    }
}
