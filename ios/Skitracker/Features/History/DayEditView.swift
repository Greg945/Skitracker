import SwiftUI

/// Skitag korrigieren: Anfang und Ende abschneiden (Heimfahrt im Auto), Lift und Abfahrt tauschen, ohne Barometer oder
/// als Test beim Gehen neu berechnen.
/// Die Aufzeichnung bleibt vollständig gespeichert, alles lässt sich zurücknehmen.
struct DayEditView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let day: SkiDayRecord
    @State private var edits = DayEdits()
    @State private var mode = TrackingMode.ski
    /// Punkte wie gespeichert
    @State private var stored: [TrackPoint] = []
    /// Punkte mit der gewählten Höhenquelle, ungekürzt
    @State private var points: [TrackPoint] = []
    @State private var segments: [Segment] = []
    @State private var suggestion: Date?
    @State private var from = 0.0
    @State private var to = 1.0
    @State private var problem: String?

    private var start: Date { points.first?.timestamp ?? day.startDate }
    private var end: Date { points.last?.timestamp ?? day.startDate }
    private func date(_ share: Double) -> Date { start.addingTimeInterval(end.timeIntervalSince(start) * share) }
    private func share(_ date: Date) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(max(date.timeIntervalSince(start) / total, 0), 1) : 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if points.count >= 2 {
                        Section {
                            VStack(alignment: .leading, spacing: Spacing.s) {
                                profile
                                slider("Anfang", value: $from, range: 0...max(to - 0.01, 0.001))
                                slider("Ende", value: $to, range: min(from + 0.01, 0.999)...1)
                            }
                            .padding(.vertical, Spacing.xs)
                            if let suggestion, share(suggestion) < to {
                                Button { withAnimation { to = share(suggestion) } } label: {
                                    Label("Heimfahrt ab \(SunText.time(suggestion)) abschneiden", systemImage: "scissors")
                                }
                                .accessibilityIdentifier("edit.suggestion")
                            }
                        } header: {
                            Text("Was zum Skitag gehört")
                        } footer: {
                            Text("Das Graue zählt nicht mit.")
                        }
                        Section {
                            ForEach(segments.filter { [.run, .lift, .walk, .other].contains($0.kind) && $0.duration >= 60 }) { row($0) }
                        } header: {
                            Text("Falsch erkannt?")
                        } footer: {
                            Text("Antippen und die richtige Art wählen.")
                        }
                        Section {
                            if DayEdits.hasGPSAltitude(stored) {
                                Toggle("Höhe nur aus dem GPS", isOn: Binding(get: { edits.usesGPSAltitudeOnly }, set: {
                                    edits.gpsAltitudeOnly = $0 ? true : nil
                                    recalculate()
                                }))
                                .accessibilityIdentifier("edit.gpsOnly")
                            }
                            Toggle("Test beim Gehen", isOn: Binding(get: { mode == .walkingTest }, set: {
                                mode = $0 ? .walkingTest : .ski
                                recalculate()
                            }))
                            .accessibilityIdentifier("edit.walkingTest")
                        } header: {
                            Text("Neu berechnen")
                        } footer: {
                            Text("„Höhe nur aus dem GPS“ rechnet den Tag, als hätte es kein Barometer gegeben. Ein Test beim Gehen zählt nicht in Statistik und Rekorden.")
                        }
                        if !day.edits.isEmpty {
                            Section {
                                Button("Alle Korrekturen zurücknehmen", systemImage: "arrow.uturn.backward", role: .destructive) { save(DayEdits()) }
                                    .accessibilityIdentifier("edit.reset")
                            }
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    if let problem { Banner(text: problem, systemImage: "exclamationmark.triangle", tint: Theme.danger) }
                }
                .themedRow()
            }
            .appScreen()
            .navigationTitle("Tag korrigieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        var new = edits
                        new.trimStart = from > 0.0005 ? date(from) : nil
                        new.trimEnd = to < 0.9995 ? date(to) : nil
                        save(new)
                    }
                    .accessibilityIdentifier("edit.save")
                }
            }
        }
        .task { load() }
    }

    private func load() {
        edits = day.edits
        mode = day.mode
        stored = environment.repository.storedPoints(of: day)
        let all = recalculate()
        from = edits.trimStart.map(share) ?? 0
        to = edits.trimEnd.map(share) ?? 1
        if let resort = environment.resort(id: day.resortID) {
            suggestion = DayEdits.suggestedEnd(points: points, segments: all) { resort.manifest.contains($0) }
        }
    }

    /// Höhe und Abschnitte mit der gewählten Höhenquelle und Art des Tages; gibt die erkannten Abschnitte zurück.
    @discardableResult
    private func recalculate() -> [Segment] {
        let analyzer = environment.repository.analyzer(for: mode)
        points = analyzer.vertical(edits.applyAltitudeSource(stored)).points
        let all = analyzer.analyze(points).segments
        segments = edits.apply(to: all)
        return all
    }

    private func save(_ new: DayEdits) {
        do {
            try environment.repository.setEdits(new, mode: mode, for: day)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Höhe über der Zeit; was wegfällt, ist grau.
    private var profile: some View {
        Canvas { ctx, size in
            let step = max(1, points.count / 300)
            let shown = Swift.stride(from: 0, to: points.count, by: step).map { points[$0] }
            guard let lo = shown.map(\.altitude).min(), let hi = shown.map(\.altitude).max(), shown.count > 1 else { return }
            var line = Path()
            for (i, p) in shown.enumerated() {
                let q = CGPoint(x: size.width * share(p.timestamp), y: 4 + (1 - (p.altitude - lo) / max(hi - lo, 20)) * (size.height - 8))
                i == 0 ? line.move(to: q) : line.addLine(to: q)
            }
            ctx.stroke(line, with: .color(Theme.pause), lineWidth: 2)
            var kept = ctx
            kept.clip(to: Path(CGRect(x: size.width * from, y: 0, width: size.width * (to - from), height: size.height)))
            kept.stroke(line, with: .color(Theme.cobalt), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        }
        .frame(height: 90)
        .accessibilityHidden(true)
    }

    private func slider(_ title: LocalizedStringKey, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(SunText.time(date(value.wrappedValue))).font(.subheadline.weight(.bold)).monospacedDigit()
            }
            Slider(value: value, in: range) { Text(title) }
                .tint(Theme.cobalt)
                .accessibilityValue(SunText.time(date(value.wrappedValue)))
        }
    }

    private func row(_ s: Segment) -> some View {
        let outside = s.end < date(from) || s.start > date(to)
        return Menu {
            ForEach([SegmentKind.run, .lift, .pause, .walk], id: \.self) { kind in
                Button {
                    edits.setKind(kind, from: s.start, to: s.end)
                    segments = edits.apply(to: segments)
                } label: {
                    if kind == s.kind { Label(kind.title, systemImage: "checkmark") } else { Text(kind.title) }
                }
            }
        } label: {
            HStack(spacing: Spacing.m) {
                Image(systemName: s.kind.systemImage).foregroundStyle(s.kind.color).frame(width: 26)
                Text(s.kind.title).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(SunText.time(s.start)) · \(s.kind == .lift && !s.isDownhillRide ? "↑ \(Format.altitude(s.ascent))" : "↓ \(Format.altitude(s.descent))")")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Theme.textSecondary)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.textTertiary)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .opacity(outside ? 0.35 : 1)
        .disabled(outside)
    }
}

#Preview {
    DayEditView(day: SkiDayRecord(startDate: .now)).environment(AppEnvironment.preview)
}
