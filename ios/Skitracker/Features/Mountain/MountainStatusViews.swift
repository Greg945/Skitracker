import SwiftUI

/// Uhrzeit zu „Stand“: heute nur die Uhrzeit, sonst mit Datum.
enum StatusText {
    static func asOf(_ date: Date, now: Date = .now) -> String {
        SunService.calendar.isDate(date, inSameDayAs: now)
            ? String(localized: "Stand \(SunText.time(date)) Uhr")
            : String(localized: "Stand \(date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "de_AT")))), \(SunText.time(date)) Uhr")
    }

    /// Minuten ab Mitternacht als Uhrzeit.
    static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    static func title(_ state: ResortStatus.State) -> String {
        switch state {
        case .open: String(localized: "offen")
        case .closed: String(localized: "geschlossen")
        case .partly: String(localized: "teilweise offen")
        }
    }
}

/// „44 von 46 Liften offen“ mit Stand; antippen zeigt, was zu ist.
struct ResortStatusCard: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort

    var body: some View {
        let service = environment.status
        Group {
            if let s = service.status {
                NavigationLink {
                    ClosedListView(resort: resort)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HStack(spacing: Spacing.l) {
                            count(s.openLifts, of: s.lifts.count, "Lifte offen")
                            Rectangle().fill(Theme.onAccent.opacity(0.4)).frame(width: 1.5, height: 44)
                            count(s.openPistes, of: s.pistes.count, "Pisten offen")
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Theme.onAccent)
                        }
                        footer(s, failed: service.failed)
                    }
                    .card(fill: Theme.cobalt)
                    .opacity(s.isFresh(at: .now) ? 1 : 0.65)
                }
                .buttonStyle(.pressable)
            } else {
                HStack(spacing: Spacing.m) {
                    if service.loading { ProgressView().controlSize(.small) }
                    Text(service.failed ? "Offene Lifte und Pisten sind gerade nicht abrufbar." : "Offene Lifte und Pisten werden geladen …")
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .card(padding: Spacing.m)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mountain.status")
        .task { await service.refresh() }
    }

    private func count(_ open: Int, of total: Int, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(open)").appText(.metric).monospacedDigit().foregroundStyle(Theme.onAccent)
                Text("von \(total)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.onAccent)
            }
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.onAccent)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footer(_ s: ResortStatus, failed: Bool) -> some View {
        let old = !s.isFresh(at: .now)
        return Text(StatusText.asOf(s.asOf) + " · " + ResortStatus.source + (old ? String(localized: " · nicht mehr aktuell") : ""))
            .font(.caption).foregroundStyle(Theme.onAccent)
    }
}

/// Was heute zu ist, darunter die Betriebszeiten der offenen Lifte.
struct ClosedListView: View {
    @Environment(AppEnvironment.self) private var environment
    let resort: Resort

    var body: some View {
        let service = environment.status
        List {
            if let s = service.status {
                let closed = s.closedGroups
                Group {
                    section(String(localized: "Geschlossene Lifte"), keys: s.lifts.keys.filter { closed.contains($0) }, empty: String(localized: "Alle Lifte sind offen."))
                    section(String(localized: "Geschlossene Pisten"), keys: s.pistes.keys.filter { closed.contains($0) }, empty: String(localized: "Alle Pisten sind offen."))
                    let partly = s.pistes.filter { $0.value == .partly }.map(\.key)
                    if !partly.isEmpty { section(String(localized: "Teilweise offen"), keys: partly, empty: "") }
                    Section("Betriebszeiten") {
                        ForEach(openingHours(s), id: \.hours) { group in
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(group.hours).font(.headline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                                Text(group.lifts.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.textSecondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Section {
                        Link(destination: ResortStatus.page) { Label("Auf ischgl.com ansehen", systemImage: "safari") }
                    } footer: {
                        Text("\(StatusText.asOf(s.asOf)). Angaben von ischgl.com ohne Gewähr. Bei Wind schließen Lifte auch kurzfristig; am Berg gelten die Anzeigen vor Ort.")
                    }
                }
                .themedRow()
            }
        }
        .appScreen()
        .navigationTitle("Heute offen")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await service.refresh(force: true) }
    }

    /// Offene Lifte mit denselben Zeiten zusammen; sonst stünde vierzigmal fast dasselbe untereinander.
    private func openingHours(_ s: ResortStatus) -> [(hours: String, lifts: [String])] {
        let open = sorted(s.lifts.filter { $0.value.isOpen && resort.lift(forGroup: $0.key) != nil }.map(\.key))
        let groups = Dictionary(grouping: open) { key in
            s.lifts[key]?.hours.map { "\(StatusText.clock($0.opens))–\(StatusText.clock($0.closes))" } ?? String(localized: "Ohne Zeitangabe")
        }
        return groups.map { (hours: $0.key, lifts: $0.value.map(resort.title(forGroup:))) }.sorted { $0.hours < $1.hours }
    }

    private func section(_ title: String, keys: [String], empty: String) -> some View {
        Section(title) {
            if keys.isEmpty {
                Label(empty, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
            }
            ForEach(sorted(keys), id: \.self) { key in
                HStack(spacing: Spacing.m) {
                    if key.hasPrefix("lift:") {
                        Image(systemName: "cablecar.fill").font(.footnote).foregroundStyle(Theme.lift)
                    } else {
                        PisteDot(color: resort.piste(forGroup: key)?.difficulty.mapColor ?? Theme.pisteGrey)
                    }
                    Text(name(key)).foregroundStyle(Theme.textPrimary)
                }
            }
        }
    }

    /// Was unsere Karte nicht kennt, mit der Nummer von ischgl.com.
    private func name(_ key: String) -> String {
        let known = resort.lift(forGroup: key) != nil || resort.piste(forGroup: key) != nil
        if known { return resort.title(forGroup: key) }
        let number = key.split(separator: ":").last.map(String.init) ?? key
        return key.hasPrefix("lift:") ? String(localized: "Lift \(number)") : String(localized: "Piste \(number)")
    }

    private func sorted(_ keys: [String]) -> [String] { keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
}

/// Lawinenstufe in einer Zeile. Betrifft vor allem Skirouten und das Gelände neben der Piste.
struct AvalancheRow: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let b = environment.status.currentAvalanche, let level = b.highest {
            Link(destination: AvalancheBulletin.page) {
                HStack(alignment: .top, spacing: Spacing.m) {
                    Text("\(level.rawValue)")
                        .font(.system(.title3, weight: .heavy).width(.expanded))
                        .foregroundStyle(level >= .considerable ? .white : Theme.ink)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(level >= .considerable ? Theme.danger : Theme.field)
                            .overlay(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).strokeBorder(Theme.outline, lineWidth: Sticker.border)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lawinen: \(b.text)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
                        Text("Wichtig für Skirouten und abseits der Pisten")
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                }
                .card(padding: Spacing.m)
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("mountain.avalanche")
        }
    }
}

/// „Spätestens 15:20 los“: letzter Weg nach Hause, mit Knopf zum Hinführen.
struct WayHomeRow: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let service = environment.wayHome
        if let info = service.info {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let left = info.remaining(at: context.date)
                let urgent = info.lift != nil && left < 45 * 60
                HStack(alignment: .top, spacing: Spacing.m) {
                    Image(systemName: left < 0 ? "exclamationmark.triangle.fill" : "house.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(urgent ? Theme.danger : Theme.accentText)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(info, left)).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                        Text(detail(info)).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if let point = environment.ownLocation {
                        Button {
                            Task {
                                if await environment.startWayHome(from: point) { environment.router.tab = .today }
                            }
                        } label: { Image(systemName: "location.north.line.fill") }
                            .buttonStyle(RoundIconButtonStyle())
                            .accessibilityLabel("Heimweg nach \(info.base.title) starten")
                    }
                }
                .padding(Spacing.m)
                .background(urgent ? Theme.danger.opacity(0.1) : Theme.field, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wayHome")
        } else if service.isStranded {
            Banner(text: service.needsHarderPistes
                   ? String(localized: "Nach \(service.base.title) geht es von hier nur über schwarze Pisten oder Skirouten. In der Navi „Alle“ wählen.")
                   : String(localized: "Mit Ski und Lift geht es heute von hier nicht mehr nach \(service.base.title)."),
                   systemImage: service.needsHarderPistes ? "exclamationmark.triangle" : "house.slash",
                   tint: service.needsHarderPistes ? Theme.warning : Theme.danger)
        }
    }

    private func title(_ info: WayHomeService.Info, _ left: TimeInterval) -> String {
        guard info.lift != nil else { return String(localized: "Heimweg ohne Lift möglich") }
        return left < 0 ? String(localized: "Sofort los nach \(info.base.title)")
                        : String(localized: "Spätestens \(SunText.time(info.latest)) los nach \(info.base.title)")
    }

    private func detail(_ info: WayHomeService.Info) -> String {
        let source = info.isLive ? String(localized: "Betriebszeiten von heute") : String(localized: "übliche Betriebszeiten")
        guard let lift = info.lift else { return String(localized: "Pisten bis etwa 17 Uhr, danach wird präpariert.") }
        return String(localized: "Sonst schließt \(lift). Mit Reserve gerechnet, \(source).")
    }
}

/// Führt zu einem Ziel: Piste, Lift, Hütte, WC, Freund, Treffpunkt. Los geht es am eigenen Standort im Skigebiet.
struct GuideButton: View {
    @Environment(AppEnvironment.self) private var environment
    let title: LocalizedStringKey
    let goal: NavigationService.Goal
    let name: String
    /// Ohne Standort im Skigebiet zeigt der Knopf die Route in der Navi, statt nur zu sagen, dass es nicht geht.
    let plansAhead: Bool
    let onStart: () -> Void
    @State private var problem: String?
    @State private var planning = false

    init(title: LocalizedStringKey = "Hinführen", point: GeoPoint, name: String) {
        self.init(title: title, goal: .point(point, title: name), name: name)
    }

    /// `onStart` läuft, sobald die Führung begonnen hat oder die Navi die Route zeigt (z. B. das Blatt schließen).
    init(title: LocalizedStringKey = "Hinführen", goal: NavigationService.Goal, name: String, plansAhead: Bool = false, onStart: @escaping () -> Void = {}) {
        self.plansAhead = plansAhead
        self.title = title
        self.goal = goal
        self.name = name
        self.onStart = onStart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button { guide() } label: {
                StickerButtonLabel(title: title, systemImage: "location.north.line.fill", isBusy: planning, fill: plansAhead ? Theme.accent : Theme.surface)
            }
            .buttonStyle(.pressable)
            .disabled(planning)
            .accessibilityLabel("Zu \(name) führen")
            .accessibilityIdentifier("guide.start")
            if let problem { Text(problem).font(.caption).foregroundStyle(Theme.textSecondary) }
        }
    }

    private func guide() {
        guard let resort = environment.defaultResort else { return }
        planning = true
        problem = nil
        Task {
            defer { planning = false }
            guard let start = await environment.currentLocation(), resort.manifest.contains(start) else {
                if plansAhead {
                    environment.router.plan(to: goal)
                    onStart()
                } else {
                    problem = String(localized: "Dafür brauche ich deinen Standort im Skigebiet.")
                }
                return
            }
            if await environment.navigation.navigate(to: goal, from: start, resort: resort) {
                environment.router.mapMode = .map
                environment.router.tab = .today
                onStart()
            } else if case .group = goal {
                problem = String(localized: "Kein Weg gefunden, der offen ist und zu deinem Können passt.")
            } else {
                problem = String(localized: "Kein Weg gefunden. Vielleicht ist der Ort zu weit neben der Piste.")
            }
        }
    }
}

/// Beschriftung der kleinen Knöpfe „Hinführen“ und „Auf der Karte“.
struct StickerButtonLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    var isBusy = false
    var fill: Color = Theme.surface

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if isBusy { ProgressView().controlSize(.small).tint(Theme.onFill(fill)) } else { Image(systemName: systemImage) }
            Text(title)
        }
        .font(.subheadline.weight(.bold))
        .lineLimit(1)
        .foregroundStyle(Theme.onFill(fill))
        .padding(.horizontal, Spacing.l)
        .frame(height: 44)
        .background { CapsuleSticker(fill: fill, offset: 2) }
    }
}

extension AppEnvironment {
    /// Eigener Standort: aus der Aufnahme, sonst vom Kompass.
    var ownLocation: GeoPoint? {
        if tracking.isRecording, let last = tracking.livePoints.last { return last.coordinate }
        return compass.location
    }

    /// Eigener Standort von jetzt. Auf „Heute“ läuft der Kompass ohne Aufnahme nicht; dann misst er hier kurz.
    func currentLocation(timeout: TimeInterval = 5) async -> GeoPoint? {
        if tracking.isRecording, let last = tracking.livePoints.last { return last.coordinate }
        compass.start()
        defer { compass.stop() }
        var deadline = Date.now.addingTimeInterval(timeout)
        while !compass.isDenied, .now < deadline {
            if let location = compass.location, let updated = compass.updated, Date.now.timeIntervalSince(updated) < 60 { return location }
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return nil }
            // Solange iOS noch nach der Erlaubnis fragt, läuft die Zeit nicht.
            if compass.isUndecided { deadline = Date.now.addingTimeInterval(timeout) }
        }
        return nil
    }
}

#Preview {
    ScrollView {
        if let resort = AppEnvironment.preview.defaultResort { ResortStatusCard(resort: resort) }
        AvalancheRow()
        WayHomeRow()
    }
    .padding()
    .environment(AppEnvironment.preview)
}
