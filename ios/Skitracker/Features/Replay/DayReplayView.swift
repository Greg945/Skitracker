import SwiftUI

/// Tag-Replay: Der gespeicherte Skitag läuft im Zeitraffer auf der Karte ab, mit Uhrzeit, Tempo,
/// Höhe und Piste bzw. Lift. Schieberegler zum Springen.
struct DayReplayView: View {
    @Environment(AppEnvironment.self) private var environment
    let day: SkiDayRecord
    @State private var points: [TrackPoint] = []
    @State private var segments: [Segment] = []
    @State private var time: TimeInterval = 0
    @State private var playing = false
    @State private var factor: Double = 120

    private static let factors: [(String, Double)] = [("60×", 60), ("120×", 120), ("300×", 300), ("900×", 900)]

    private var duration: TimeInterval {
        guard let first = points.first, let last = points.last else { return 0 }
        return last.timestamp.timeIntervalSince(first.timestamp)
    }

    private var index: Int {
        guard let first = points.first else { return 0 }
        return DayTimeline.index(at: first.timestamp.addingTimeInterval(time), in: points)
    }

    var body: some View {
        Group {
            if let resort = environment.resort(id: day.resortID) ?? environment.defaultResort, !points.isEmpty {
                ZStack(alignment: .bottom) {
                    ResortMap(resort: resort,
                              track: MapTrack(points: points, segments: segments, revision: points.count),
                              fitToTrack: true,
                              marker: points[index].coordinate)
                    panel(resort)
                }
            } else if points.isEmpty {
                ProgressView()
            } else {
                PlaceholderView(title: "Keine Kartendaten", systemImage: "map", message: "Für diesen Tag gibt es keine Karte.")
            }
        }
        .navigationTitle("Tag abspielen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .task {
            let track = await environment.repository.track(of: day)
            segments = track.segments
            points = track.points
        }
        .task(id: playing) { await play() }
        .onDisappear { playing = false }
    }

    private func panel(_ resort: Resort) -> some View {
        let p = points[index]
        let segment = DayTimeline.segment(containing: index, in: segments)
        return VStack(spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.timestamp.formatted(date: .omitted, time: .standard))
                    .appText(.title).monospacedDigit().foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("replay.time")
                Spacer()
                if let segment {
                    Label(activity(segment, resort), systemImage: segment.kind.systemImage)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(segment.kind.color)
                        .lineLimit(1)
                }
            }
            HStack(alignment: .top, spacing: Spacing.m) {
                FigureLabel(value: Format.speed(p.speed), title: "Tempo")
                FigureLabel(value: Format.altitude(p.altitude), title: "Höhe")
                FigureLabel(value: Format.runs(segments.count { $0.kind == .run && $0.start <= p.timestamp }), title: "bis hier")
            }
            SegmentTimeline(segments: segments)
            Slider(value: $time, in: 0...max(duration, 1))
                .accessibilityIdentifier("replay.slider")
            HStack {
                Button {
                    if time >= duration { time = 0 }
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                }
                .buttonStyle(RoundIconButtonStyle(dark: true, size: 48))
                .accessibilityLabel(playing ? "Pause" : "Abspielen")
                .accessibilityIdentifier("replay.play")
                GroupPicker(selection: $factor, options: Self.factors.map { ($0.1, $0.0) })
            }
        }
        .tint(Theme.cobalt)
        .card(padding: Spacing.l, radius: Radius.xl, raised: true)
        .padding(Spacing.m)
    }

    private func activity(_ s: Segment, _ resort: Resort) -> String {
        if let key = s.primaryKey { return resort.title(forGroup: key) }
        return s.kind.activityTitle
    }

    /// Spielt ab, bis das Ende erreicht ist oder Pause gedrückt wird (~20 Bilder pro Sekunde).
    private func play() async {
        guard playing else { return }
        let step: Duration = .milliseconds(50)
        while playing, !Task.isCancelled {
            try? await Task.sleep(for: step)
            // Pausen laufen zehnmal so schnell: Beim Mittagessen gibt es nichts zu sehen.
            let resting = DayTimeline.segment(containing: index, in: segments)?.kind == .pause
            time = min(time + 0.05 * factor * (resting ? 10 : 1), duration)
            if time >= duration { playing = false }
        }
    }
}
