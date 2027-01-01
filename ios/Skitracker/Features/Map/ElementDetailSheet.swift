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
    /// Unter dem Kopf steht immer nur eine Gruppe, sonst wird das Blatt endlos.
    enum Page: Hashable { case info, ratings, rides }
    @State var page = Page.info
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
                        actions   // ganz oben, damit „Hierhin navigieren“ auch im halben Blatt gleich zu sehen ist
                        ElementHeroCard(selection: selection, stats: stats, facts: facts, sunDay: sunDay, rating: environment.crewRatings.summary(for: key))
                        if pages.count > 1 {
                            GroupPicker(selection: $page, options: pages.map { ($0, title(of: $0)) })
                                .accessibilityIdentifier("map.detail.page")
                        }
                    }
                    .heroHeader()
                }
                .listSectionSpacing(0)   // der Abschnitt ist leer, sonst klafft unter der Auswahl eine Lücke
                Group {
                    switch shownPage {
                    case .info:
                        todayStatus
                        if let profiles, !profiles.isEmpty { PisteProfileSection(profiles: profiles, marker: marker) }
                        switch selection {
                        // Noch nie gefahren: Dann stehen Länge, Höhenmeter und Fahrzeit schon im Kopf.
                        case .piste: if stats?.rides.isEmpty == false { piste(facts) }
                        case .lift(let l): lift(l, facts)
                        }
                        connections
                        if let sunDay { SunSection(day: sunDay) }
                    case .ratings:
                        if case .piste(let p) = selection { PisteRatingSection(piste: p) }
                    case .rides:
                        if case .piste = selection { FriendTimesSection(key: key) }
                        if let stats, !stats.rides.isEmpty {
                            if stats.isLift { yourLiftStats(stats) } else { yourPisteStats(stats) }
                            rides(stats)
                        }
                    }
                }
                .themedRow()
                if shownPage == .info, let video {
                    Section { PisteVideoCard(video: video).id(video).bareRow() }
                }
            }
            .appScreen()
            .navigationTitle(shortTitle)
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
                // Schon gelesene Tage: sofort da. Sonst neben dem Hauptthread, damit das Blatt ruckelfrei aufgeht.
                await environment.repository.prepareSegments(of: days)
                guard !Task.isCancelled else { return }
                // Die Länge entscheidet, welche Fahrten für die Bestzeit zählen; auch das neben dem Hauptthread.
                var fullLength: Double?
                if case .piste(let p) = selection {
                    let ways = resort.pistes.filter { $0.groupKey == p.groupKey }
                    fullLength = await Task.detached(priority: .userInitiated) { PisteProfile.fullLength(of: ways) }.value
                    guard !Task.isCancelled else { return }
                }
                stats = compute(fullLength: fullLength)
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
            .task { await environment.refreshPisteTimes() }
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

    /// Zur Navi und zur Karte.
    private var actions: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            GuideButton(title: isOverMap ? "Hierhin navigieren" : "Navigieren", goal: .group(key), name: title, plansAhead: true) { dismiss() }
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

    private var hasFriendTimes: Bool {
        if case .piste = selection { !environment.friendTimes(on: key).isEmpty } else { false }
    }

    private var pages: [Page] {
        var pages = [Page.info]
        if case .piste = selection { pages.append(.ratings) }
        if stats?.rides.isEmpty == false || hasFriendTimes { pages.append(.rides) }
        return pages
    }

    /// Wer beim Antippen einer anderen Piste auf „Fahrten“ stand, sieht dort nichts: dann die Infos.
    private var shownPage: Page { pages.contains(page) ? page : .info }

    private func title(of page: Page) -> String {
        switch page {
        case .info: if case .lift = selection { String(localized: "Der Lift") } else { String(localized: "Die Piste") }
        case .ratings: String(localized: "Bewertungen")
        case .rides: stats?.rides.isEmpty == false ? String(localized: "Deine Fahrten") : String(localized: "Zeiten")
        }
    }

    /// Der ganze Name steht groß im Kopf darunter.
    private var shortTitle: String {
        switch selection {
        case .piste(let p): p.ref.map { String(localized: "Piste \($0)") } ?? p.title
        case .lift(let l): l.ref.map { String(localized: "Lift \($0)") } ?? l.title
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
        case .piste(let p): resort.facts(forPisteGroup: p.groupKey, profile: profiles?.first)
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
    private func piste(_ f: ElementFacts) -> some View {
        Section("Zahlen") {
            StatGrid {
                if f.length > 0 {
                    StatCell(title: "Länge", value: Format.distance(f.length))
                        .accessibilityIdentifier("map.detail.length")
                }
                if let t = f.estimatedRunTime {
                    StatCell(title: "Fahrzeit", value: "ca. \(Format.hoursMinutes(max(t, 60)))",
                             detail: "bei Ø \(Int((ElementFacts.typicalRunSpeed * 3.6).rounded())) km/h")
                }
                if let drop = f.drop { StatCell(title: "Höhenunterschied", value: Format.altitude(drop)) }
                if let g = f.gradient { StatCell(title: "Ø Gefälle", value: Self.percent(g)) }
            }
            .padding(.vertical, Spacing.xs)
        }
    }

    @ViewBuilder
    private func lift(_ l: Lift, _ f: ElementFacts) -> some View {
        Section("Zahlen") {
            StatGrid {
                if let d = f.duration { StatCell(title: "Fahrzeit", value: Format.duration(d), detail: "laut Plan") }
                if let v = f.speed {
                    StatCell(title: "Tempo", value: Format.speed(v),
                             detail: "\(v.formatted(.number.precision(.fractionLength(1)))) m/s")
                }
                StatCell(title: "Länge", value: Format.distance(f.length))
                    .accessibilityIdentifier("map.detail.length")
                if let bottom = f.bottom { StatCell(title: "Talstation", value: Format.altitude(bottom)) }
                if let top = f.top { StatCell(title: "Bergstation", value: Format.altitude(top)) }
                if let drop = f.drop { StatCell(title: "Höhenunterschied", value: Format.altitude(drop)) }
                if let c = f.capacity { StatCell(title: "Kapazität", value: "\(Int(c))", detail: "Pers./h") }
            }
            .padding(.vertical, Spacing.xs)
            if l.heated == true || l.bubble == true {
                LabeledContent("Ausstattung", value: [l.heated == true ? "Sitzheizung" : nil,
                                                       l.bubble == true ? "Wetterschutzhaube" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    // MARK: Deine Werte

    /// Nur, was weder im Kopf (Bestzeit, Höchsttempo) noch in der Liste darunter steht.
    private func yourPisteStats(_ s: ElementStats) -> some View {
        Section {
            StatGrid {
                if let avg = s.averageTime { StatCell(title: "Ø Zeit", value: Format.duration(avg)) }
                if let fast = s.fastestAverage { StatCell(title: "Bestes Ø-Tempo", value: Format.speed(fast.averageSpeed), highlight: Theme.record) }
                StatCell(title: "Strecke insgesamt", value: Format.distance(s.totalDistance))
                firstRide(s)
            }
            .padding(.vertical, Spacing.xs)
        } footer: {
            if s.fastestTime == nil { Text("Bestzeit und Ø Zeit gibt es, sobald du die Piste fast ganz gefahren bist.") }
        }
    }

    private func yourLiftStats(_ s: ElementStats) -> some View {
        Section {
            StatGrid {
                if let w = s.longestWait, w > 0 { StatCell(title: "Längste Wartezeit", value: Format.duration(w)) }
                firstRide(s)
            }
            .padding(.vertical, Spacing.xs)
        }
    }

    @ViewBuilder
    private func firstRide(_ s: ElementStats) -> some View {
        if let first = s.firstRide { StatCell(title: "Erste Fahrt", value: first.start.formatted(Self.dayFormat)) }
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
            Text("Alle Fahrten")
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

    private static func percent(_ value: Double) -> String {
        "\(Int(value.rounded())) %"
    }

    private func compute(fullLength: Double?) -> ElementStats {
        let inputs = days.map { day in
            RecordBook.DayInput(id: day.id, date: day.startDate,
                                segments: environment.repository.segments(of: day), maxAltitude: day.maxAltitude)
        }
        return ElementStats(key: key, days: inputs, fullLength: fullLength)
    }
}
