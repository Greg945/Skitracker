import SwiftUI

/// Treffpunkt mit den Freunden: wo, wann, wer ihn gesetzt hat, mit Weg dorthin. Ohne Treffpunkt ein Knopf zum Ausmachen.
struct MeetingPointCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var choosing = false
    @State private var confirmClear = false

    var body: some View {
        let live = environment.crewLive
        if live.hasFriends {
            Group {
                if let m = live.meetingPoint, let point = m.point {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.time.map { "Treffpunkt um \(SunText.time($0))" } ?? "Treffpunkt").font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                                Text(m.title).appText(.title).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                Text(live.meetingHost.map { "von \($0.name)" } ?? "von dir").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                            }
                            Spacer()
                            Menu {
                                Button("Ändern", systemImage: "pencil") { choosing = true }
                                if live.meetingHost == nil {
                                    Button("Aufheben", systemImage: "xmark", role: .destructive) { confirmClear = true }
                                } else {
                                    Button("Bei mir ausblenden", systemImage: "eye.slash") { live.clearMeetingPoint() }
                                }
                            } label: { Image(systemName: "ellipsis") }
                                .buttonStyle(RoundIconButtonStyle(size: 40))
                                .accessibilityLabel("Treffpunkt ändern")
                        }
                        GuideButton(point: point, name: m.title)
                    }
                    .card(fill: Theme.markerSoft)
                    .accessibilityIdentifier("crew.meet")
                } else {
                    Button { choosing = true } label: { Label("Treffpunkt", systemImage: "flag.fill") }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("crew.meet.set")
                }
            }
            .sheet(isPresented: $choosing) { MeetingPointSheet() }
            .confirmationDialog("Treffpunkt für alle aufheben?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Aufheben", role: .destructive) { live.clearMeetingPoint() }
            }
        }
    }
}

/// Ort wählen (dein Standort oder eine Talstation) und auf Wunsch eine Uhrzeit.
struct MeetingPointSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var withTime = false
    @State private var time = Self.nextQuarter()

    private static func nextQuarter() -> Date {
        Date(timeIntervalSince1970: ((Date.now.timeIntervalSince1970 + 1800) / 900).rounded(.up) * 900)
    }

    private var huts: [ResortPlace] {
        environment.places.filter { $0.kind == .hut && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)) }
    }

    private var stations: [Lift] {
        var seen = Set<String>()
        let all = (environment.defaultResort?.lifts ?? [])
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .filter { seen.insert($0.groupKey).inserted }
        return query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Toggle("Mit Uhrzeit", isOn: $withTime.animation()).tint(Theme.cobalt)
                        if withTime { DatePicker("Um", selection: $time, displayedComponents: .hourAndMinute) }
                    }
                    if let here = environment.ownLocation {
                        Section {
                            Button { choose(here, String(localized: "Standort von \(environment.crew.myName)")) } label: {
                                Label("Hier, wo ich gerade bin", systemImage: "location.fill")
                            }
                        }
                    }
                    if !huts.isEmpty {
                        Section("An einer Hütte") {
                            ForEach(huts) { hut in
                                Button { choose(hut.point, hut.title) } label: {
                                    Label { Text(hut.title) } icon: { Image(systemName: hut.systemImage).foregroundStyle(Theme.accentText) }
                                        .foregroundStyle(Theme.textPrimary)
                                        .frame(minHeight: 32)
                                }
                            }
                        }
                    }
                    Section("An einer Talstation") {
                        ForEach(stations) { lift in
                            Button {
                                if let p = lift.line.first { choose(p, String(localized: "Talstation \(environment.defaultResort?.title(forGroup: lift.groupKey) ?? lift.title)")) }
                            } label: {
                                Label { Text(environment.defaultResort?.title(forGroup: lift.groupKey) ?? lift.title) } icon: {
                                    Image(systemName: "cablecar.fill").foregroundStyle(Theme.lift)
                                }
                                .foregroundStyle(Theme.textPrimary)
                                .frame(minHeight: 32)
                            }
                        }
                    }
                }
                .themedRow()
            }
            .appScreen()
            .searchable(text: $query, prompt: "Hütte oder Lift suchen")
            .navigationTitle("Treffpunkt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        .onAppear { environment.compass.start() }
        .onDisappear { environment.compass.stop() }
    }

    private func choose(_ point: GeoPoint, _ title: String) {
        environment.crewLive.setMeetingPoint(point, title: title, at: withTime ? time : nil)
        dismiss()
    }
}

#Preview { MeetingPointSheet().environment(AppEnvironment.preview) }
