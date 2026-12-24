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
    @AppStorage("replayCheck.poorReception") private var testsPoorReception = false

    private struct Result: Sendable {
        var baro = ReplayCheck.Outcome()
        var gps = ReplayCheck.Outcome()
        var problems: [String] = []
        var expected: ReplayLog.Expected?
        /// Härtetest je Stufe; leer, wenn er aus ist oder keine Piste erkannt wurde.
        var hardness: [ReplayCheck.Hardness] = []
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
        .background { AppBackground() }
        .navigationTitle("Auswertung prüfen")
        .navigationBarTitleDisplayMode(.inline)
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
            Toggle(isOn: $testsPoorReception) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Härtetest: schlechter Empfang").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                    Text("Stört das GPS in vier Stufen, je dreimal, ohne Barometer. Dauert länger.").font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            .tint(Theme.accent)
            .disabled(running != nil)
            .accessibilityIdentifier("replayCheck.poorReception")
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
                    if !r.hardness.isEmpty { hardness(r.hardness) }
                }
            } else {
                Text(item.isBundled ? "Mitgeliefert" : "Eigene Rohdaten").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Je Stufe: wie oft Abfahrten und Lifte genau stimmten und wie weit die Summen abwichen.
    private func hardness(_ list: [ReplayCheck.Hardness]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Bei schlechtem Empfang").font(.subheadline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            ForEach(list) { h in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("GPS auf \(h.level.title) genau").foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: Spacing.s)
                        Text("\(h.exact) von \(h.outcomes.count) genau richtig")
                            .fontWeight(.semibold)
                            .foregroundStyle(h.exact == h.outcomes.count ? Theme.success : Theme.textPrimary)
                    }
                    .font(.subheadline)
                    Text(Self.detail(h)).font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }

    private static func detail(_ h: ReplayCheck.Hardness) -> String {
        func range(_ value: (ReplayCheck.Outcome) -> Int) -> String {
            let v = h.outcomes.map(value), low = v.min() ?? 0, high = v.max() ?? 0
            return low == high ? "\(low)" : "\(low)–\(high)"
        }
        func share(_ v: Double) -> String { v.formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: "de_AT"))) }
        return "\(range(\.runs)) Abfahrten, \(range(\.lifts)) Lifte · daneben: Strecke \(share(h.distance)), bergab \(share(h.descent))"
    }

    /// Wert mit Barometer; weicht der ohne Barometer ab, steht er darunter.
    private func cell(_ title: LocalizedStringKey, _ r: Result, _ value: (ReplayCheck.Outcome) -> String) -> StatCell {
        let baro = value(r.baro), gps = value(r.gps)
        return StatCell(title: title, value: baro, detail: baro == gps ? nil : "nur GPS: \(gps)")
    }

    // MARK: Rechnen

    private func check() async {
        results = [:]
        let checker = ReplayCheck(analyzer: environment.repository.analyzer), poor = testsPoorReception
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
                    // Abseits echter Pisten fehlen Trassen und Gelände, dort sagt der Härtetest nichts über das Skigebiet
                    if poor, r.gps.matchedRuns > 0 {
                        r.hardness = PoorReception.levels.map { checker.hardness(log, normal: r.gps, level: $0) }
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
                    + r.hardness.map { "\n  GPS \($0.level.title): \($0.exact) von \($0.outcomes.count) genau, \(Self.detail($0))" }.joined()
            }
        }.joined(separator: "\n")
    }
}

#Preview {
    NavigationStack { ReplayCheckView() }
        .environment(AppEnvironment.preview)
}
