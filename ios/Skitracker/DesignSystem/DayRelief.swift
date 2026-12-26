import SwiftUI

/// Das Erkennungszeichen der App: ein Skitag als Bergsilhouette. Mit dem Lift geht es hoch,
/// auf der Piste runter. Klein in jeder Tageszeile, groß im Tagesdetail.
struct DayRelief: View {
    struct Sample: Equatable {
        /// 0…1 über die Zeit des Tages
        var x: Double
        var altitude: Double
        var kind: SegmentKind
    }

    let samples: [Sample]
    var lineWidth: CGFloat = 2
    /// Fläche unter der Linie (Schnee mit Lavendel-Schatten).
    var filled = true
    /// Auf einer roten Tafel: Abfahrten weiß statt rot.
    var onRed = false

    var body: some View {
        Canvas { ctx, size in
            guard samples.count > 1,
                  let lo = samples.map(\.altitude).min(), let hi = samples.map(\.altitude).max() else { return }
            let range = max(hi - lo, 50)
            let inset = lineWidth
            func pt(_ s: Sample) -> CGPoint {
                CGPoint(x: s.x * size.width,
                        y: inset + (1 - (s.altitude - lo) / range) * (size.height - inset * 2))
            }
            if filled {
                var area = Path()
                area.move(to: CGPoint(x: pt(samples[0]).x, y: size.height))
                for s in samples { area.addLine(to: pt(s)) }
                area.addLine(to: CGPoint(x: pt(samples[samples.count - 1]).x, y: size.height))
                area.closeSubpath()
                ctx.fill(area, with: .linearGradient(Gradient(colors: onRed ? [.white.opacity(0.3), .white.opacity(0.05)] : [Theme.cobaltSoft, Theme.cobaltSoft.opacity(0.2)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            // Linie stückweise nach Abschnitt gefärbt
            var i = 0
            while i < samples.count - 1 {
                let kind = samples[i].kind
                var line = Path()
                line.move(to: pt(samples[i]))
                var j = i + 1
                while j < samples.count {
                    line.addLine(to: pt(samples[j]))
                    if samples[j].kind != kind { break }
                    j += 1
                }
                ctx.stroke(line, with: .color(onRed && kind != .lift ? (kind == .run ? .white : Theme.marker) : Self.color(kind)),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                i = min(j, samples.count - 1)
                if j >= samples.count { break }
            }
        }
        .accessibilityHidden(true)
    }

    private static func color(_ kind: SegmentKind) -> Color {
        switch kind {
        case .run: Theme.run
        case .lift: Theme.lift
        default: Theme.quiet
        }
    }
}

extension DayRelief {
    /// Grob aus den Abschnitten: je Abschnitt Start- und Zielhöhe (für Listen, ohne Trackpunkte).
    static func samples(segments: [Segment]) -> [Sample] {
        guard let first = segments.first, let last = segments.last else { return [] }
        let start = first.start, total = max(1, last.end.timeIntervalSince(start))
        var out: [Sample] = []
        for s in segments {
            let x0 = s.start.timeIntervalSince(start) / total, x1 = s.end.timeIntervalSince(start) / total
            out.append(Sample(x: x0, altitude: s.startAltitude, kind: s.kind))
            out.append(Sample(x: x1, altitude: s.endAltitude, kind: s.kind))
        }
        return out
    }

    /// Fein aus den Trackpunkten (höchstens `limit` Stützstellen), gefärbt nach Abschnitt.
    static func samples(points: [TrackPoint], segments: [Segment], limit: Int = 400) -> [Sample] {
        guard let first = points.first, let last = points.last else { return [] }
        let total = max(1, last.timestamp.timeIntervalSince(first.timestamp))
        let step = max(1, points.count / limit)
        var out: [Sample] = []
        var seg = 0
        for i in Swift.stride(from: 0, to: points.count, by: step) {
            while seg < segments.count - 1, segments[seg].endIndex < i { seg += 1 }
            out.append(Sample(x: points[i].timestamp.timeIntervalSince(first.timestamp) / total,
                              altitude: points[i].altitude,
                              kind: segments.isEmpty ? .other : segments[seg].kind))
        }
        return out
    }
}

#Preview {
    let kinds: [SegmentKind] = [.lift, .run, .lift, .run, .queue, .lift, .run]
    let alts = [1400.0, 2300, 1700, 2600, 1800, 1800, 2700, 1400]
    let samples = kinds.enumerated().flatMap { i, k in
        [DayRelief.Sample(x: Double(i) / 7, altitude: alts[i], kind: k),
         DayRelief.Sample(x: Double(i + 1) / 7, altitude: alts[i + 1], kind: k)]
    }
    return VStack {
        DayRelief(samples: samples, lineWidth: 3).frame(height: 160)
        DayRelief(samples: samples, lineWidth: 1.5).frame(width: 96, height: 32)
    }
    .padding()
    .background(Theme.page)
}
