import SwiftData
import SwiftUI

/// Rückblick direkt nach dem Beenden: die Zahlen des Tages, neue Rekorde und zum ersten Mal gefahrene Pisten.
struct FinishedDayView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let day: SkiDayRecord
    @State private var highlights: DayHighlights?
    @State private var relief: [DayRelief.Sample] = []
    @State private var suggestedEnd: Date?
    @State private var toRate: [String] = []
    @State private var sharing = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text(highlights?.isFirstDay == true ? "Dein erster Skitag!" : "Das war dein Tag")
                    .appText(.display).foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)   // zweizeilig wäre der Strich breiter als das letzte Wort
                    .markerMark()
                    .accessibilityIdentifier("finished.title")
                VStack(alignment: .leading, spacing: 0) {
                    BigNumber(formatted: Format.altitude(day.descent), style: .hero)
                    Text("bergab").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                }
                if relief.count > 1 { DayRelief(samples: relief, lineWidth: 2.5).frame(height: 90).accessibilityHidden(true) }
                TileGrid(columns: 3) {
                    StatTile(title: "Abfahrten", value: "\(day.runCount)")
                    StatTile(title: "Spitze", value: Format.speed(day.maxSpeed))
                    StatTile(title: "Strecke", value: Format.distance(day.distance))
                }
                if let h = highlights {
                    if !h.records.isEmpty { records(h.records) }
                    if !h.newPistes.isEmpty { newPistes(h.newPistes) }
                }
                if !toRate.isEmpty { RatePistesCard(keys: toRate) }
                if let end = suggestedEnd { trimHint(end) }
                if let message { Banner(text: message, systemImage: "info.circle", tint: Theme.accentText) }
                VStack(spacing: Spacing.m) {
                    Button {
                        dismiss()
                        environment.router.historyPage = .days
                        environment.router.openDay = day.id
                        environment.router.tab = .history
                    } label: { Label("Ganzen Tag ansehen", systemImage: "calendar") }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("finished.open")
                    Button { sharing = true } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Fertig") { dismiss() }
                        .font(.headline.weight(.bold)).foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .accessibilityIdentifier("finished.done")
                }
            }
            .padding(Spacing.l)
        }
        .background { AppBackground() }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $sharing) { ShareDayView(day: day) }
        .task(id: day.id) { await load() }
    }

    private func load() async {
        let repository = environment.repository
        let segments = repository.segments(of: day)
        relief = DayRelief.samples(segments: segments)
        if toRate.isEmpty, day.mode == .ski { toRate = RatePistesCard.unrated(segments, environment: environment) }
        let before = ((try? repository.allDays()) ?? []).filter { $0.id != day.id && !$0.isActive && $0.mode == .ski && $0.startDate < day.startDate }
        await repository.prepareSegments(of: before)
        guard !Task.isCancelled else { return }
        func input(_ d: SkiDayRecord, _ s: [Segment]) -> RecordBook.DayInput {
            .init(id: d.id, date: d.startDate, segments: s, maxAltitude: d.maxAltitude, descent: d.descent)
        }
        let counted = environment.defaultResort.map { Set(PisteCollection.numberedPistes(of: $0).keys) } ?? []
        highlights = DayHighlights.compute(day: input(day, segments), before: before.map { input($0, repository.segments(of: $0)) },
                                           countedPistes: counted)
        if let resort = environment.resort(id: day.resortID), day.edits.isEmpty {
            let points = await repository.track(of: day).points
            guard !Task.isCancelled else { return }
            suggestedEnd = DayEdits.suggestedEnd(points: points, segments: segments) { resort.manifest.contains($0) }
        }
    }

    private func records(_ entries: [RecordBook.Entry]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(entries.count == 1 ? "Neuer Rekord" : "\(entries.count) neue Rekorde", systemImage: "trophy.fill")
                .font(.headline.weight(.bold))
            ForEach(entries) { e in
                HStack {
                    Text(e.kind.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(e.formattedValue).font(.subheadline.weight(.heavy)).monospacedDigit()
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .card(fill: Theme.markerSoft)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("finished.records")
    }

    private func newPistes(_ keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(keys.count == 1 ? "Zum ersten Mal gefahren" : "\(keys.count) Pisten zum ersten Mal gefahren")
                .font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: Spacing.s)], spacing: Spacing.s) {
                ForEach(keys, id: \.self) { key in
                    let piste = environment.defaultResort?.piste(forGroup: key)
                    Text(piste?.ref ?? "?")
                        .font(.system(.subheadline, weight: .heavy).width(.expanded))
                        .foregroundStyle(Theme.onFill(piste?.difficulty.mapColor ?? Theme.run))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(RoundedRectangle(cornerRadius: Radius.s, style: .continuous).fill(piste?.difficulty.mapColor ?? Theme.run))
                        .accessibilityLabel(piste?.title ?? "Piste")
                }
            }
        }
        .card()
    }

    private func trimHint(_ end: Date) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Heimfahrt mitgezählt?").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text("Nach \(end.formatted(date: .omitted, time: .shortened)) hast du das Skigebiet verlassen. Ohne diesen Teil stimmen Strecke und Höchsttempo.")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            Button {
                var edits = day.edits
                edits.trimEnd = end
                do {
                    try environment.repository.setEdits(edits, for: day)
                    message = String(localized: "Abgeschnitten. Im Tag unter „Korrigieren“ lässt es sich zurücknehmen.")
                    withAnimation(Motion.enter) { suggestedEnd = nil }
                    Task { await load() }
                } catch { message = error.localizedDescription }
            } label: { Label("Heimfahrt abschneiden", systemImage: "scissors") }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityIdentifier("finished.trim")
        }
        .card()
    }
}

#Preview {
    FinishedDayView(day: SkiDayRecord(startDate: .now))
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
