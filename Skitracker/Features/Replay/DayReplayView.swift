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
            points = environment.repository.points(of: day)
            segments = environment.repository.segments(of: day)
        }
        .task(id: playing) { await play() }
        .onDisappear { playing = false }
    }

    private func panel(_ resort: Resort) -> some View {
        let p = points[index]
        let segment = DayTimeline.segment(containing: index, in: segments)
        return VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(p.timestamp.formatted(date: .omitted, time: .standard))
                    .font(.title2.weight(.bold)).monospacedDigit()
                    .accessibilityIdentifier("replay.time")
                Spacer()
                if let segment {
                    Label(activity(segment, resort), systemImage: segment.kind.systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(segment.kind.color)
                        .lineLimit(1)
                }
            }
            HStack {
                Label(Format.speed(p.speed), systemImage: "speedometer")
                Spacer()
                Label(Format.altitude(p.altitude), systemImage: "mountain.2")
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            Slider(value: $time, in: 0...max(duration, 1))
                .accessibilityIdentifier("replay.slider")
            HStack {
                Button {
                    if time >= duration { time = 0 }
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Circle())
                .accessibilityLabel(playing ? "Pause" : "Abspielen")
                .accessibilityIdentifier("replay.play")
                Picker("Tempo", selection: $factor) {
                    ForEach(Self.factors, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding()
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
            time = min(time + 0.05 * factor, duration)
            if time >= duration { playing = false }
        }
    }
}
