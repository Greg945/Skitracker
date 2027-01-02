import SwiftUI

/// Berg → „Bus“: alle Fahrten zwischen Skigebiet und Ferienwohnung, ganz ohne Netz.
struct BusPage: View {
    @Environment(AppEnvironment.self) private var environment
    let plan: BusPlan
    @State private var toHome = true
    @State private var day = 0
    @State private var showsEarlier = false
    @State private var expanded: String?
    @State private var editsHome = false
    @State private var choosing: End?
    @State private var showsPlans = false

    /// Welche Haltestelle gerade gewählt wird.
    private enum End: String, Identifiable {
        case home, valley
        var id: String { rawValue }
    }

    private var homeStop: String? {
        let home = environment.home.home
        return home.stop ?? home.point.flatMap { plan.nearestStop(to: $0)?.name }
    }

    /// Die Ferienwohnung selbst ist gewählt, keine andere Haltestelle.
    private var usesHome: Bool { environment.home.home.stop == nil && homeStop != nil }

    private var valleyStop: String { environment.home.home.valleyStop ?? plan.valley }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            page(now: context.date)
        }
        .sheet(isPresented: $editsHome) { HomeSheet() }
        .sheet(item: $choosing) { end in
            StopSheet(plan: plan, selected: end == .home ? homeStop : valleyStop, isHome: end == .home && usesHome) {
                environment.home.useNearestStop()
                if end == .valley { toHome.toggle() }   // die Wohnung steht dann in der angetippten Zeile
                expanded = nil
            } onPick: { name in
                if end == .home { environment.home.setStop(name) } else { environment.home.setValleyStop(name) }
                expanded = nil
            }
        }
        .sheet(isPresented: $showsPlans) { BusTimetables(plan: plan, homeStop: homeStop) }
        .onChange(of: toHome) { expanded = nil }
        .onChange(of: day) { expanded = nil }
    }

    private func page(now: Date) -> some View {
        PageScroll {
            GroupPicker(selection: $toHome, options: [(true, String(localized: "Nach Hause")), (false, String(localized: "Zum Skigebiet"))])
                .accessibilityIdentifier("bus.direction")
            VStack(spacing: 0) {
                stopRow("Von", toHome ? .valley : .home)
                Divider().overlay(Theme.stroke)
                stopRow("Nach", toHome ? .home : .valley)
            }
            .padding(.horizontal, Spacing.m)
            .background { StickerShape(raised: false) }
            if let homeStop {
                timetable(from: toHome ? valleyStop : homeStop, to: toHome ? homeStop : valleyStop, now: now)
            } else if environment.home.home.point != nil {
                Banner(text: String(localized: "In der Nähe deiner Ferienwohnung hält kein Bus. Wähl oben eine Haltestelle."), systemImage: "info.circle")
            } else {
                Button { editsHome = true } label: { Label("Ferienwohnung eintragen", systemImage: "house.fill") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("bus.home")
            }
            Button { showsPlans = true } label: { Label("Ganze Fahrpläne", systemImage: "tablecells") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("bus.plans")
            Link(destination: plan.url) { Label("Offizieller Fahrplan", systemImage: "safari") }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func stopRow(_ label: LocalizedStringKey, _ end: End) -> some View {
        Button { choosing = end } label: {
            HStack(spacing: Spacing.m) {
                Text(label).foregroundStyle(Theme.textSecondary).frame(width: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    if end == .home, usesHome { Label("Ferienwohnung", systemImage: "house.fill").foregroundStyle(Theme.textPrimary) }
                    Text((end == .home ? homeStop : valleyStop) ?? String(localized: "Haltestelle wählen"))
                        .font(end == .home && usesHome ? .footnote.weight(.semibold) : .subheadline.weight(.bold))
                        .foregroundStyle(end == .home && usesHome ? Theme.textSecondary : Theme.textPrimary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
            .font(.subheadline.weight(.bold))
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Haltestelle ändern")
        .accessibilityIdentifier("bus.stop.\(end.rawValue)")
    }

    @ViewBuilder
    private func timetable(from: String, to: String, now: Date) -> some View {
        let date = BusPlan.calendar.date(byAdding: .day, value: day, to: now) ?? now
        let minute = BusPlan.minute(of: now)
        let all = plan.journeys(from: from, to: to, on: date)
        let upcoming = day == 0 ? all.filter { $0.departure >= minute } : all
        let earlier = all.count - upcoming.count
        if day == 0, let next = upcoming.first { nextBus(next, minutes: next.departure - minute) }
        GroupPicker(selection: $day, options: [(0, String(localized: "Heute")), (1, String(localized: "Morgen")), (2, weekday(now))])
            .accessibilityIdentifier("bus.day")
        if !plan.covers(date) {
            Banner(text: String(localized: "Der Plan gilt nur im Winter 2026/27, bis \(plan.end.split(separator: "-").reversed().joined(separator: "."))."),
                   systemImage: "info.circle")
        } else if all.isEmpty {
            Banner(text: String(localized: "Zwischen diesen Haltestellen fährt an diesem Tag kein direkter Bus."), systemImage: "info.circle")
        } else if upcoming.isEmpty, let last = all.last {
            Banner(text: String(localized: "Heute fährt kein Bus mehr. Der letzte war um \(BusPlan.clock(last.departure))."), systemImage: "info.circle")
        }
        if earlier > 0 {
            Button { withAnimation(Motion.enter) { showsEarlier.toggle() } } label: {
                Label(showsEarlier ? "Frühere ausblenden" : "Frühere zeigen (\(earlier))", systemImage: "clock.arrow.circlepath")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        let shown = showsEarlier ? all : upcoming
        if !shown.isEmpty {
            SectionTitle(title: "\(shown.count) Fahrten")
            LazyVStack(spacing: 0) {
                ForEach(shown) { journey in
                    if journey.id != shown.first?.id { Divider().overlay(Theme.stroke) }
                    row(journey, gone: day == 0 && journey.departure < minute)
                }
            }
            .card(padding: Spacing.m)
        }
    }

    private func weekday(_ now: Date) -> String {
        let date = BusPlan.calendar.date(byAdding: .day, value: 2, to: now) ?? now
        var style = Date.FormatStyle.dateTime.weekday(.wide).locale(Locale(identifier: "de_AT"))
        style.timeZone = BusPlan.calendar.timeZone
        return date.formatted(style)
    }

    private func nextBus(_ next: BusPlan.Journey, minutes: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Nächster Bus").appText(.eyebrow)
            Text(minutes == 0 ? "jetzt" : minutes < 60 ? "in \(minutes) min" : "in \(minutes / 60) h \(minutes % 60) min").appText(.display)
            Text("\(BusPlan.clock(next.departure)) ab, \(BusPlan.clock(next.arrival)) an · \(BusPlan.name(ofLine: next.line))").font(.subheadline.weight(.semibold))
        }
        .monospacedDigit()
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.cobalt)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bus.next")
    }

    /// Eine Fahrt; aufgeklappt mit allen Halten.
    private func row(_ j: BusPlan.Journey, gone: Bool) -> some View {
        let open = expanded == j.id
        return Button { withAnimation(Motion.enter) { expanded = open ? nil : j.id } } label: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(spacing: Spacing.s) {
                    Text(BusPlan.clock(j.departure)).font(.title3.weight(.heavy)).foregroundStyle(gone ? Theme.textTertiary : Theme.textPrimary)
                    Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                    Text(BusPlan.clock(j.arrival)).font(.subheadline.weight(.semibold)).foregroundStyle(gone ? Theme.textTertiary : Theme.textSecondary)
                    Spacer(minLength: 0)
                    StickerChip(text: BusPlan.name(ofLine: j.line), fill: j.line == "12" ? Theme.marker : Theme.cobaltSoft)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Theme.textTertiary)
                }
                .frame(minHeight: 48)
                if open {
                    ForEach(j.calls, id: \.self) { call in
                        HStack(spacing: Spacing.m) {
                            Text(BusPlan.clock(call.minute)).fontWeight(.bold).frame(width: 48, alignment: .leading)
                            Text(call.stop)
                            Spacer(minLength: 0)
                        }
                        .font(.footnote)
                        .foregroundStyle(gone ? Theme.textTertiary : Theme.textPrimary)
                    }
                    .padding(.bottom, Spacing.xxs)
                }
            }
            .monospacedDigit()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(open ? "Halte ausblenden" : "Alle Halte zeigen")
    }
}

extension BusPlan {
    static func name(ofLine line: String) -> String { line == "12" ? String(localized: "Skibus 12") : String(localized: "Linie \(line)") }
}

/// Ferienwohnung oder eine Haltestelle aus dem ganzen Plan wählen, von Landeck talaufwärts.
private struct StopSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let plan: BusPlan
    let selected: String?
    let isHome: Bool
    let onHome: () -> Void
    let onPick: (String) -> Void
    @State private var editsHome = false

    private var nearest: String? { environment.home.home.point.flatMap { plan.nearestStop(to: $0)?.name } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let nearest {
                        Button {
                            onHome()
                            dismiss()
                        } label: {
                            HStack {
                                Label("Ferienwohnung", systemImage: "house.fill").foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Text(nearest).font(.footnote).foregroundStyle(Theme.textSecondary)
                                if isHome { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                            }
                            .frame(minHeight: 32)
                        }
                        .accessibilityIdentifier("bus.stop.useHome")
                    }
                    Button { editsHome = true } label: {
                        Label(environment.home.home.point == nil ? "Ferienwohnung eintragen" : "Ferienwohnung ändern", systemImage: "mappin.and.ellipse")
                            .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("bus.stop.editHome")
                }
                .themedRow()
                Section("Haltestellen") {
                    ForEach(plan.stops) { stop in
                        Button {
                            onPick(stop.name)
                            dismiss()
                        } label: {
                            HStack {
                                Text(stop.name).foregroundStyle(Theme.textPrimary)
                                Spacer()
                                if stop.name == selected, !isHome { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                            }
                            .frame(minHeight: 32)
                        }
                    }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle("Haltestelle wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .sheet(isPresented: $editsHome) { HomeSheet() }
        }
    }
}

/// Die ganzen Fahrpläne beider Linien als Tabelle, wie auf dem Aushang: Halte links, jede Fahrt eine Spalte.
private struct BusTimetables: View {
    @Environment(\.dismiss) private var dismiss
    let plan: BusPlan
    let homeStop: String?
    @State private var line = ""
    @State private var up = true
    @State private var day = 0
    @State private var table = BusPlan.Timetable(stops: [], trips: [])

    /// Abstand zwischen zwei Zeilen; oben und unten je die Hälfte, damit alle Streifen gleich hoch sind.
    private static let gap: CGFloat = 12

    private struct Choice: Equatable {
        var line: String
        var up: Bool
        var day: Int
    }

    private var date: Date { BusPlan.calendar.date(byAdding: .day, value: day, to: .now) ?? .now }

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.s) {
                Group {
                    GroupPicker(selection: $line, options: plan.lines.map { ($0, BusPlan.name(ofLine: $0)) })
                        .accessibilityIdentifier("plans.line")
                    GroupPicker(selection: $up, options: [true, false].map { ($0, String(localized: "Nach \(plan.destination(line: line, up: $0))")) })
                        .accessibilityIdentifier("plans.direction")
                    GroupPicker(selection: $day, options: (0..<7).map { ($0, dayName($0)) })
                        .accessibilityIdentifier("plans.day")
                }
                .padding(.horizontal, Spacing.m)
                if table.trips.isEmpty {
                    Banner(text: plan.covers(date) ? String(localized: "An diesem Tag fährt hier kein Bus.") : String(localized: "Für diesen Tag gibt es keinen Plan."),
                           systemImage: "info.circle")
                        .padding(.horizontal, Spacing.m)
                    Spacer()
                } else {
                    ScrollView { grid }
                }
            }
            .padding(.top, Spacing.s)
            .background { AppBackground() }
            .navigationTitle("Fahrpläne")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .onAppear { if line.isEmpty { line = plan.lines.first ?? "" } }
        .onChange(of: Choice(line: line, up: up, day: day), initial: true) { table = plan.timetable(line: line, up: up, on: date) }
    }

    private func dayName(_ offset: Int) -> String {
        if offset == 0 { return String(localized: "Heute") }
        let date = BusPlan.calendar.date(byAdding: .day, value: offset, to: .now) ?? .now
        let weekday = BusPlan.calendar.component(.weekday, from: date)
        return ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"][weekday - 1]
    }

    /// Die erste Fahrt, die heute noch irgendwo unterwegs ist.
    private var current: Int? {
        guard day == 0 else { return nil }
        let now = BusPlan.minute(of: .now)
        return table.trips.firstIndex { ($0.compactMap(\.self).last ?? 0) >= now }
    }

    private var grid: some View {
        HStack(alignment: .top, spacing: 0) {
            column(table.stops.joined(separator: "\n"), bold: true)
                .padding(.horizontal, Spacing.s)
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.stroke).frame(width: 1.5) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(table.trips.indices, id: \.self) { i in
                            column(table.trips[i].map { $0.map(BusPlan.clock) ?? "–" }.joined(separator: "\n"), bold: i == current)
                                .padding(.horizontal, Spacing.s)
                                .id(i)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(current ?? 0, anchor: .leading) }
                .onChange(of: Choice(line: line, up: up, day: day)) {
                    Task { proxy.scrollTo(current ?? 0, anchor: .leading) }   // erst wenn die neue Tabelle steht
                }
            }
        }
        .background { stripes }
        .padding(.bottom, Spacing.l)
    }

    /// Ein Text je Spalte statt tausend einzelner Felder, so scrollt es flüssig.
    private func column(_ text: String, bold: Bool) -> some View {
        Text(verbatim: text)
            .font(.footnote.weight(bold ? .bold : .medium))
            .monospacedDigit()
            .lineSpacing(Self.gap)
            .foregroundStyle(Theme.textPrimary)
            .fixedSize()
            .padding(.vertical, Self.gap / 2)
    }

    /// Jede zweite Zeile getönt, die Haltestelle der Ferienwohnung farbig.
    private var stripes: some View {
        VStack(spacing: 0) {
            ForEach(table.stops, id: \.self) { stop in
                let isOdd = (table.stops.firstIndex(of: stop) ?? 0) % 2 == 1
                Rectangle().fill(stop == homeStop ? Theme.cobaltSoft : isOdd ? Theme.stroke : Theme.surface)
            }
        }
    }
}

#Preview {
    if let plan = ResortLoader().bus("ischgl") { BusPage(plan: plan).environment(AppEnvironment.preview) }
}
