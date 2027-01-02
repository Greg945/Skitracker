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

    /// Welche Haltestelle gerade gewählt wird.
    private enum End: String, Identifiable {
        case home, valley
        var id: String { rawValue }
    }

    private var homeStop: String? {
        let home = environment.home.home
        return home.stop ?? home.point.flatMap { plan.nearestStop(to: $0)?.name }
    }

    private var valleyStop: String { environment.home.home.valleyStop ?? plan.valley }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            page(now: context.date)
        }
        .sheet(isPresented: $editsHome) { HomeSheet() }
        .sheet(item: $choosing) { end in
            StopSheet(stops: plan.stops, selected: end == .home ? homeStop : valleyStop) { name in
                if end == .home { environment.home.setStop(name) } else { environment.home.setValleyStop(name) }
                expanded = nil
            }
        }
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
            } else {
                Button { editsHome = true } label: { Label("Ferienwohnung eintragen", systemImage: "house.fill") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("bus.home")
            }
            Link(destination: plan.url) { Label("Offizieller Fahrplan", systemImage: "safari") }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func stopRow(_ label: LocalizedStringKey, _ end: End) -> some View {
        Button { choosing = end } label: {
            HStack(spacing: Spacing.m) {
                Text(label).foregroundStyle(Theme.textSecondary).frame(width: 44, alignment: .leading)
                Text((end == .home ? homeStop : valleyStop) ?? String(localized: "Haltestelle wählen")).foregroundStyle(Theme.textPrimary)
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
            Text("\(BusPlan.clock(next.departure)) ab, \(BusPlan.clock(next.arrival)) an · \(lineName(next.line))").font(.subheadline.weight(.semibold))
        }
        .monospacedDigit()
        .foregroundStyle(Theme.onAccent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: Theme.cobalt)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bus.next")
    }

    private func lineName(_ line: String) -> String { line == "12" ? String(localized: "Skibus 12") : String(localized: "Linie \(line)") }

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
                    StickerChip(text: lineName(j.line), fill: j.line == "12" ? Theme.marker : Theme.cobaltSoft)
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

/// Haltestelle aus dem ganzen Plan wählen, von Landeck talaufwärts.
private struct StopSheet: View {
    @Environment(\.dismiss) private var dismiss
    let stops: [BusPlan.Stop]
    let selected: String?
    let onPick: (String) -> Void

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(stops) { stop in
                    Button {
                        onPick(stop.name)
                        dismiss()
                    } label: {
                        HStack {
                            Text(stop.name).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if stop.name == selected { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                        }
                        .frame(minHeight: 32)
                    }
                    .themedRow()
                }
                .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
            }
            .appScreen()
            .navigationTitle("Haltestelle wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }
}

#Preview {
    if let plan = ResortLoader().bus("ischgl") { BusPage(plan: plan).environment(AppEnvironment.preview) }
}
