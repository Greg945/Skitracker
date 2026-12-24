import SwiftUI

/// Entwickler: alle Replays (mitgelieferte und eigene Rohdaten) durch die echte Auswertung schicken, mit und ohne Barometer.
/// Mitgelieferte Tage haben Sollwerte; bei eigenen zeigt der Vergleich, ob das Barometer etwas ändert.
struct ReplayCheckView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var items: [ReplayCatalog.Item] = []
    @State private var results: [URL: Result] = [:]
    @State private var running: URL?
    /// Zählt je Durchlauf hoch, 0 = noch keiner.
    @State private var pass = 0

    private struct Result: Sendable {
        var baro = ReplayCheck.Outcome()
        var gps = ReplayCheck.Outcome()
        var problems: [String] = []
        var expected: ReplayLog.Expected?
        var error: String?

        var isGood: Bool { error == nil && problems.isEmpty }
    }

    var body: some View {
        PageScroll {
            header
            ForEach(items) { item in
                card(item)
            }
        }
        .navigationTitle("Auswertung prüfen")
        .task { if items.isEmpty { items = environment.replayCatalog.items() } }
        .task(id: pass) { if pass > 0 { await check() } }
        .toolbar {
            if running == nil, !results.isEmpty {
                ShareLink(item: report) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Bericht teilen")
            }
        }
    }

    // MARK: Teile

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("replayCheck.summary")
            Button { pass += 1 } label: {
                Label(running == nil ? "Alle prüfen" : "Rechnet \(results.count + 1) von \(items.count) …", systemImage: "checkmark.seal")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(running != nil || items.isEmpty || environment.tracking.isRecording)
            .accessibilityIdentifier("replayCheck.start")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var summary: String {
        if environment.tracking.isRecording { return String(localized: "Geht erst nach dem Skitag, das Rechnen kostet Akku.") }
        guard running == nil, !results.isEmpty else {
            return String(localized: "Schickt jedes Replay durch die echte Auswertung und vergleicht mit den Sollwerten. Gespeichert wird nichts.")
        }
        let bad = results.values.count { !$0.isGood }
        return bad == 0 ? String(localized: "Alles in Ordnung.") : String(localized: "\(bad) von \(results.count) weichen ab.")
    }

    @ViewBuilder
    private func card(_ item: ReplayCatalog.Item) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                Text(item.displayName).font(.headline).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                if running == item.url {
                    ProgressView()
                } else if let r = results[item.url] {
                    Image(systemName: !r.isGood ? "exclamationmark.triangle.fill" : r.expected == nil ? "minus.circle" : "checkmark.circle.fill")
                        .foregroundStyle(!r.isGood ? Theme.danger : r.expected == nil ? Theme.textTertiary : Theme.success)
                        .accessibilityLabel(!r.isGood ? "Weicht ab" : r.expected == nil ? "Ohne Sollwerte" : "In Ordnung")
                }
            }
            if let r = results[item.url] {
                if let error = r.error {
                    Text(error).font(.footnote).foregroundStyle(Theme.danger)
                } else {
                    ForEach(r.problems, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.danger) }
                    StatGrid {
                        cell("Abfahrten", r) { "\($0.runs)" }
                        cell("Liftfahrten", r) { "\($0.lifts)" }
                        cell("Abfahrten mit Piste", r) { "\($0.matchedRuns)" }
                        cell("Bergab", r) { Format.altitude($0.descent) }
                        StatCell(title: "Strecke", value: Format.distance(r.baro.distance),
                                 detail: r.expected.map { ReplayCheck.percent(r.baro.distance / max($0.distance, 1) - 1) + " zum Soll" })
                        StatCell(title: "Höchsttempo", value: Format.speed(r.baro.maxSpeed),
                                 detail: r.expected.map { "Soll " + Format.speed($0.maxSpeed) })
                        StatCell(title: "Punkte", value: "\(r.baro.points)", detail: "\(r.baro.rejected) verworfen")
                        StatCell(title: "Rechenzeit", value: r.baro.seconds.formatted(.number.precision(.fractionLength(2))) + " s")
                    }
                }
            } else {
                Text(item.isBundled ? "Mitgeliefert" : "Eigene Rohdaten").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Wert mit Barometer; weicht der ohne Barometer ab, steht er darunter.
    private func cell(_ title: LocalizedStringKey, _ r: Result, _ value: (ReplayCheck.Outcome) -> String) -> StatCell {
        let baro = value(r.baro), gps = value(r.gps)
        return StatCell(title: title, value: baro, detail: baro == gps ? nil : "nur GPS: \(gps)")
    }

    // MARK: Rechnen

    private func check() async {
        results = [:]
        let checker = ReplayCheck(analyzer: environment.repository.analyzer)
        for item in items {
            guard !Task.isCancelled else { break }
            running = item.url
            let url = item.url
            results[url] = await Task.detached(priority: .utility) {
                do {
                    // Ohne die IMU-Begleitdatei: Die Erkennung braucht sie nicht, und sie ist groß.
                    let log = try ReplayParser.parse(Data(contentsOf: url))
                    var r = Result(baro: checker.run(log, usesBarometer: true), gps: checker.run(log, usesBarometer: false), expected: log.header.expected)
                    if let e = r.expected {
                        r.problems = checker.problems(r.baro, expected: e)
                        r.problems += checker.problems(r.gps, expected: e).filter { !r.problems.contains($0) }.map { "Nur GPS: \($0)" }
                    }
                    return r
                } catch {
                    return Result(error: error.localizedDescription)
                }
            }.value
        }
        running = nil
    }

    private var report: String {
        "Skitracker \(AppVersion.display)\n" + items.compactMap { item in
            results[item.url].map { r in
                func line(_ o: ReplayCheck.Outcome) -> String {
                    "\(o.runs) Abfahrten (\(o.matchedRuns) mit Piste), \(o.lifts) Lifte, \(Int(o.distance)) m, \(Int(o.descent)) hm, \(Format.speed(o.maxSpeed))"
                }
                let state = r.error ?? (r.expected == nil ? "ohne Sollwerte" : r.problems.isEmpty ? "ok" : r.problems.joined(separator: "; "))
                return "\n\(item.displayName): \(state)" + (r.error == nil ? "\n  Barometer: \(line(r.baro))\n  nur GPS:   \(line(r.gps))" : "")
            }
        }.joined(separator: "\n")
    }
}

#Preview {
    NavigationStack { ReplayCheckView() }
        .environment(AppEnvironment.preview)
}
