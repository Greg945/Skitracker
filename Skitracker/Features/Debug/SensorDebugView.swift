import SwiftUI

/// Diagnose: Sensoren live ansehen oder einen Replay-Skitag durchspielen.
/// Auch auf dem iPhone nützlich, weil es dort keinen Debugger gibt.
struct SensorDebugView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = SensorDebugModel()
    @State private var replays: [ReplayCatalog.Item] = []
    @State private var selection: Selection = .live

    enum Selection: Hashable {
        case live
        case replay(URL)
    }

    private static let speeds: [(String, Double)] = [
        ("1×", 1), ("10×", 10), ("60×", 60), ("300×", 300), ("Sofort", .infinity),
    ]

    var body: some View {
        Form {
            Group {
                sourceSection
                if let replay = model.replay { replaySection(replay) }
                valuesSection
                countsSection
                if case .live = selection { permissionsSection }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle("Diagnose")
        .task { replays = environment.replayCatalog.items() }
        .onDisappear { model.stop() }
    }

    private var sourceSection: some View {
        Section("Quelle") {
            Picker("Quelle", selection: $selection) {
                Text("Live-Sensoren").tag(Selection.live)
                ForEach(replays) { item in
                    Text("Replay: \(item.displayName)").tag(Selection.replay(item.url))
                }
            }
            .disabled(model.isRunning)

            if case .replay = selection {
                Picker("Tempo", selection: $model.replaySpeed) {
                    ForEach(Self.speeds, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.segmented)
            }

            Button(model.isRunning ? "Stoppen" : "Starten", systemImage: model.isRunning ? "stop.fill" : "play.fill") {
                if model.isRunning {
                    model.stop()
                } else {
                    Task { await model.start(mode: mode, environment: environment) }
                }
            }
            .accessibilityIdentifier("debug.startStop")

            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            ForEach(model.sourceNames, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func replaySection(_ replay: ReplaySensorSource) -> some View {
        Section("Replay") {
            ProgressView(value: replay.progress) {
                Text(replay.log.header.name).font(.caption)
            }
            LabeledContent("Position im Tag", value: "\(Format.duration(replay.currentOffset)) / \(Format.duration(replay.log.duration))")
            if let truth = replay.currentTruth {
                LabeledContent("Soll-Segment", value: truth.rawValue)
                    .accessibilityIdentifier("debug.truth")
            }
        }
    }

    private var valuesSection: some View {
        Section("Werte (ungefiltert)") {
            LabeledContent("Geschwindigkeit", value: Format.speed(model.stats.lastLocation?.speed))
            LabeledContent("Höchstgeschwindigkeit", value: Format.speed(model.stats.maxSpeed))
            LabeledContent("Strecke", value: Format.distance(model.stats.distance))
                .accessibilityIdentifier("debug.distance")
            LabeledContent("GPS-Höhe", value: Format.altitude(model.stats.lastLocation?.altitude))
            LabeledContent("Barometer relativ", value: Format.altitude(model.stats.lastAltitude?.relativeAltitude))
            LabeledContent("Höhenmeter bergab", value: Format.altitude(model.stats.descent))
            LabeledContent("Höhenmeter bergauf", value: Format.altitude(model.stats.ascent))
            LabeledContent("GPS-Genauigkeit", value: model.stats.lastLocation.map { Format.distance($0.horizontalAccuracy) } ?? "–")
            LabeledContent("Bewegung", value: model.stats.lastActivity.map { "\($0.kind.rawValue) (\($0.confidence.rawValue))" } ?? "–")
            LabeledContent("Zeit", value: Format.duration(model.stats.elapsed))
        }
    }

    private var countsSection: some View {
        Section("Ereignisse") {
            LabeledContent("GPS-Punkte", value: "\(model.stats.locationCount)")
                .accessibilityIdentifier("debug.locationCount")
            LabeledContent("Barometer", value: "\(model.stats.altitudeCount)")
            LabeledContent("Bewegung", value: "\(model.stats.activityCount)")
        }
    }

    private var permissionsSection: some View {
        Section("Berechtigungen") {
            LabeledContent("Standort", value: environment.permissions.location.title)
            LabeledContent("Genauer Standort", value: environment.permissions.preciseLocation ? "Ja" : "Nein")
            LabeledContent("Bewegung & Fitness", value: environment.permissions.motionTitle)
            if environment.permissions.location == .notDetermined {
                Button("Standort erlauben") { environment.permissions.requestWhenInUse() }
            }
        }
    }

    private var mode: SensorDebugModel.Mode {
        switch selection {
        case .live: .live
        case .replay(let url): replays.first(where: { $0.url == url }).map { .replay($0) } ?? .live
        }
    }
}

#Preview {
    NavigationStack { SensorDebugView() }
        .environment(AppEnvironment.preview)
}
