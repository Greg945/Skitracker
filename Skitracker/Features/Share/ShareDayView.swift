import SwiftUI

/// Vorschau des Teilen-Bilds eines Skitags und Teilen-Knopf (Nachrichten, WhatsApp, Fotos …).
struct ShareDayView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let day: SkiDayRecord
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(radius: 10, y: 4)
                        .accessibilityIdentifier("share.preview")
                    ShareLink(item: Image(uiImage: image),
                              preview: SharePreview("Mein Skitag", image: Image(uiImage: image))) {
                        Label("Bild teilen", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("share.button")
                } else {
                    ProgressView("Bild wird erstellt …")
                }
            }
            .padding()
            .frame(maxHeight: .infinity)
            .navigationTitle("Skitag teilen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fertig") { dismiss() } }
            }
            .task { image = render() }
        }
    }

    private func render() -> UIImage? {
        let points = environment.repository.points(of: day)
        let segments = environment.repository.segments(of: day)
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

    private let ink = Color.white
    private let soft = Color.white.opacity(0.7)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "de_AT"))))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(soft)
                Text(day.resortName ?? "Skitag")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            TrackSketch(points: points, segments: segments)
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 10) {
                big(Format.altitude(day.descent), "bergab")
                big(Format.speed(day.maxSpeed), "Höchsttempo")
            }
            HStack(spacing: 10) {
                small("\(day.runs)", "Abfahrten")
                small("\(day.lifts)", "Lifte")
                small(Format.distance(day.distance), "Strecke")
            }
            HStack {
                if let longest = day.longestRun {
                    Label("Längste Abfahrt \(Format.distance(longest))", systemImage: "ruler")
                }
                Spacer()
                Label("Skitracker", systemImage: "figure.skiing.downhill")
                    .fontWeight(.semibold)
            }
            .font(.system(size: 12))
            .foregroundStyle(soft)
        }
        .padding(22)
        .frame(width: 360, height: 450)
        .background(
            LinearGradient(colors: [Color(red: 0.05, green: 0.16, blue: 0.36), Color(red: 0.13, green: 0.42, blue: 0.68)],
                           startPoint: .top, endPoint: .bottom)
        )
        .environment(\.colorScheme, .dark)
    }

    private func big(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 12)).foregroundStyle(soft)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func small(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 11)).foregroundStyle(soft)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, alignment: .leading)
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
            let pad = 16.0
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
                ctx.stroke(path, with: .color(.white.opacity(s.kind == .lift ? 0.55 : 0.3)),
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
