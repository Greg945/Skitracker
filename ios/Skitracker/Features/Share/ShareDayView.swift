import SwiftData
import SwiftUI

/// Vorschau des Teilen-Bilds eines Skitags und Teilen-Knopf (Nachrichten, WhatsApp, Fotos …).
struct ShareDayView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let day: SkiDayRecord
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: Spacing.l + 4) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(Rectangle())
                        .shadow(color: Theme.shadow, radius: 16, y: 8)
                        .accessibilityIdentifier("share.preview")
                    ShareLink(item: Image(uiImage: image),
                              preview: SharePreview("Mein Skitag", image: Image(uiImage: image))) {
                        Label("Bild teilen", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("share.button")
                } else {
                    ProgressView("Bild wird erstellt …")
                }
            }
            .padding()
            .frame(maxHeight: .infinity)
            .appScreen()
            .navigationTitle("Skitag teilen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fertig") { dismiss() } }
            }
            .task { image = await render() }
        }
    }

    private func render() async -> UIImage? {
        let track = await environment.repository.track(of: day)
        // Zeichnen hält kurz alles an: erst, wenn das Blatt fertig hochgeglitten ist.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, day.modelContext != nil else { return nil }
        let points = track.points, segments = track.segments
        let card = ShareCard(day: ShareCard.Info(day: day, segments: segments,
                                                 resortName: environment.resort(id: day.resortID)?.manifest.name),
                             points: points, segments: segments)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3   // 1080 × 1350 Pixel, passt für Instagram und Nachrichten
        return renderer.uiImage
    }
}

/// Das Bild: Datum, Skigebiet, Track nach Tempo eingefärbt und die wichtigsten Zahlen.
/// Feste Größe und eigene Farben, damit es im hellen wie dunklen Modus gleich aussieht.
struct ShareCard: View {
    struct Info {
        var date: Date
        var resortName: String?
        var runs: Int
        var lifts: Int
        var distance: Double
        var descent: Double
        var maxSpeed: Double
        var longestRun: Double?
        var duration: TimeInterval?

        init(day: SkiDayRecord, segments: [Segment], resortName: String?) {
            let summary = DaySummary(segments: segments)
            date = day.startDate
            self.resortName = resortName
            runs = summary.runs.count
            lifts = summary.lifts.count
            distance = day.distance
            descent = day.descent
            maxSpeed = day.maxSpeed
            longestRun = summary.longestRun?.distance
            duration = day.endDate.map { $0.timeIntervalSince(day.startDate) }
        }
    }

    let day: Info
    let points: [TrackPoint]
    let segments: [Segment]

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                PosterScene(motif: .gondola(0.16), clear: 120)
                VStack(alignment: .leading, spacing: 0) {
                    Text(PosterText.place(day.resortName)).font(.system(size: 72, weight: .heavy)).tracking(-2)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(PosterText.date(day.date)).font(.system(size: 20, weight: .semibold)).padding(.top, -10)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20).padding(.top, 8)
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Int(day.descent.rounded()).formatted(.number.locale(Locale(identifier: "de_DE"))))
                        .font(.system(size: 62, weight: .heavy)).tracking(-2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .padding(.vertical, -10)
                    Text("Höhenmeter").font(.system(size: 15, weight: .semibold))
                    Text("\(Format.runs(day.runs)), \(Format.speed(day.maxSpeed)), \(Format.distance(day.distance))")
                        .font(.system(size: 13, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                TrackSketch(points: points, segments: segments).frame(width: 104, height: 104).background(Theme.iceSoft)
            }
            .foregroundStyle(Theme.night)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Theme.paper)
        }
        .frame(width: 360, height: 450)
        .environment(\.colorScheme, .light)
    }
}

/// Der Track als Linie ohne Karte: Abfahrten nach Tempo, Lifte gestrichelt.
struct TrackSketch: View {
    let points: [TrackPoint]
    let segments: [Segment]

    var body: some View {
        Canvas { ctx, size in
            guard points.count > 1 else { return }
            let proj = LocalProjection(origin: points[points.count / 2].coordinate)
            let xy = points.map { proj.project($0.coordinate) }
            let minE = xy.map(\.east).min()!, maxE = xy.map(\.east).max()!
            let minN = xy.map(\.north).min()!, maxN = xy.map(\.north).max()!
            let pad = 10.0
            let scale = min((size.width - 2 * pad) / max(maxE - minE, 50), (size.height - 2 * pad) / max(maxN - minN, 50))
            let ox = (size.width - (maxE - minE) * scale) / 2, oy = (size.height - (maxN - minN) * scale) / 2
            func pt(_ i: Int) -> CGPoint {
                CGPoint(x: ox + (xy[i].east - minE) * scale, y: size.height - oy - (xy[i].north - minN) * scale)
            }
            let segs = segments.isEmpty
                ? [Segment(kind: .other, start: .now, end: .now, startIndex: 0, endIndex: points.count - 1)] : segments
            for s in segs where s.kind != .run {
                let hi = min(s.endIndex + 1, points.count - 1)
                guard hi > s.startIndex else { continue }
                var path = Path()
                path.move(to: pt(s.startIndex))
                for i in s.startIndex + 1...hi { path.addLine(to: pt(i)) }
                ctx.stroke(path, with: .color(s.kind == .lift ? Theme.lift : Theme.quiet.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: s.kind == .lift ? [3, 3] : []))
            }
            for s in segs where s.kind == .run {
                let hi = min(s.endIndex + 1, points.count - 1)
                for piece in SpeedHeatmap.pieces(points, range: s.startIndex...hi) {
                    var path = Path()
                    path.move(to: pt(piece.range.lowerBound))
                    for i in piece.range.dropFirst() { path.addLine(to: pt(i)) }
                    ctx.stroke(path, with: .color(Color(speed: piece.speed)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
