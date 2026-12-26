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
            DayPosterHeader(day: day, resort: environment.resort(id: day.resortID)?.manifest.name,
                            title: highlights?.isFirstDay == true ? String(localized: "Dein erster Skitag") : nil)
            VStack(alignment: .leading, spacing: Spacing.l) {
                if relief.count > 1 { DayRelief(samples: relief, lineWidth: 2.5).frame(height: 90).accessibilityHidden(true) }
                TileGrid(columns: 2) {
                    StatTile(title: "Strecke", value: Format.distance(day.distance))
                    StatTile(title: "Dauer", value: Format.hoursMinutes((day.endDate ?? day.startDate).timeIntervalSince(day.startDate)))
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
        .ignoresSafeArea(edges: .top)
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
                        .foregroundStyle(Theme.onFill(piste?.difficulty.mapColor ?? Theme.glacierDeep))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Rectangle().fill(piste?.difficulty.mapColor ?? Theme.glacierDeep))
                        .accessibilityLabel(piste?.title ?? "Piste")
                }
            }
        }
        .card()
    }

    private func trimHint(_ end: Date) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Heimfahrt mitgezählt?").font(.headline.weight(.bold)).foregroundStyle(Theme.textPrimary)
            Text("Nach \(end.clockTime) hast du das Skigebiet verlassen. Ohne diesen Teil stimmen Strecke und Höchsttempo.")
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

/// Der Tag als großes Plakat: Ort und Datum am Himmel, darunter auf Papier die Höhenmeter.
struct DayPosterHeader: View {
    let day: SkiDayRecord
    let resort: String?
    var title: String?

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                PosterScene(motif: .gondola(0.18), clear: 150)
                VStack(alignment: .leading, spacing: 0) {
                    Text(PosterText.place(resort))
                        .font(.custom(PosterFont.family, size: 84, relativeTo: .largeTitle).weight(.heavy)).tracking(-2.5)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("finished.title")
                    Text(title.map { "\($0), \(PosterText.date(day.startDate))" } ?? PosterText.date(day.startDate))
                        .font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.top, -10)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.xl)
            }
            .frame(height: 470)
            HStack(alignment: .center) {
                Text(Int(day.descent.rounded()).formatted(.number.locale(Locale(identifier: "de_DE"))))
                    .font(.custom(PosterFont.family, size: 80, relativeTo: .largeTitle).weight(.heavy)).tracking(-3)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.vertical, -14)
                Spacer(minLength: Spacing.s)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("Höhenmeter")
                    Text(Format.runs(day.runCount))
                    Text(Format.speed(day.maxSpeed))
                }
                .font(.body.weight(.semibold)).monospacedDigit().fixedSize()
            }
            .foregroundStyle(Theme.night)
            .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
            .background(Theme.paper)
            .accessibilityElement(children: .combine)
        }
    }
}

#Preview {
    FinishedDayView(day: SkiDayRecord(startDate: .now))
        .environment(AppEnvironment.preview)
        .modelContainer(AppEnvironment.preview.modelContainer)
}
