import SwiftUI

/// Sensor-Labor (Einstellungen → Entwickler), angelehnt an phyphox: jeder Sensor des iPhones einzeln
/// mit Live-Kurven und CSV-Export, dazu kleine Experimente und eine Übersicht, welche Sensoren die
/// Aufzeichnung wofür nutzt.
struct SensorLabView: View {
    var body: some View {
        List {
            Group {
                Section {
                    NavigationLink { InclinometerView() } label: {
                        LabRow(title: "Hangneigung", subtitle: "iPhone auf den Hang legen: Winkel, Gefälle, Pistenfarbe",
                               systemImage: "angle", tint: Theme.glowViolet)
                    }
                    .accessibilityIdentifier("lab.experiment.incline")
                    NavigationLink { SensorLabDetailView(sensor: .altitudeComparison) } label: {
                        LabRow(title: "Höhen-Vergleich", subtitle: "GPS, absolute Höhe und Barometer gleichzeitig",
                               systemImage: LabSensor.altitudeComparison.systemImage, tint: Theme.lift)
                    }
                    .accessibilityIdentifier("lab.experiment.altitude")
                } header: {
                    Text("Experimente")
                }

                ForEach(LabSensor.Group.allCases, id: \.self) { group in
                    Section(group.title) {
                        ForEach(LabSensor.allCases.filter { $0.group == group && $0 != .altitudeComparison }) { sensor in
                            NavigationLink { SensorLabDetailView(sensor: sensor) } label: {
                                LabRow(title: sensor.title, subtitle: availability(sensor),
                                       systemImage: sensor.systemImage, tint: Theme.accent,
                                       dimmed: !LabSensorReader.isAvailable(sensor))
                            }
                            .accessibilityIdentifier("lab.sensor.\(sensor.rawValue)")
                        }
                    }
                }

                Section {
                    SensorStrategyView()
                } header: {
                    Text("Was die Aufzeichnung nutzt")
                } footer: {
                    Text("Messungen hier laufen nur, solange die Ansicht offen ist. CSV-Export nach „Pause“ über das Teilen-Symbol oben rechts.")
                }
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle("Sensor-Labor")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("lab.screen")
    }

    private func availability(_ sensor: LabSensor) -> String {
        guard LabSensorReader.isAvailable(sensor) else { return "Auf diesem Gerät nicht verfügbar" }
        return sensor.channels.filter(\.charted).map(\.name).joined(separator: " · ")
    }
}

private struct LabRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    var dimmed = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            IconBadge(systemImage: systemImage, tint: dimmed ? Theme.textTertiary : tint, size: 32)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title).foregroundStyle(dimmed ? Theme.textTertiary : Theme.textPrimary)
                Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
            }
        }
        .padding(.vertical, Spacing.xxs)
    }
}

/// Welche Sensoren die Aufzeichnung nutzt und warum (Stand 8.12.2026).
private struct SensorStrategyView: View {
    private struct Item: Identifiable {
        let title: String
        let systemImage: String
        let role: String
        let tint: Color
        var id: String { title }
    }

    private let items: [Item] = [
        Item(title: "GPS", systemImage: "location.fill",
             role: "Position, Tempo (Doppler) und Strecke. Alte Cache-Punkte beim Start werden verworfen. „Präzise“ nutzt den Navigationsmodus (GPS plus Bewegungssensoren).",
             tint: Theme.success),
        Item(title: "Barometer", systemImage: "barometer",
             role: "Höhenmeter und Lift-Erkennung: auf Dezimeter fein, aber driftet mit dem Wetter.",
             tint: Theme.success),
        Item(title: "Absolute Höhe", systemImage: "mountain.2",
             role: "Neu: Apples Fusion aus Barometer und GPS korrigiert die Drift (±10 m statt ±30 m der reinen GPS-Höhe).",
             tint: Theme.success),
        Item(title: "Bewegungs-Coprozessor", systemImage: "figure.walk",
             role: "Stillstand, Gehen, Fahrzeug: weckt GPS aus der Auto-Pause. Fast stromlos.",
             tint: Theme.success),
        Item(title: "Beschleunigung + Gyroskop", systemImage: "gyroscope",
             role: "Nur im Profil „Präzise“: Stöße bestätigen den Sturz-Hinweis. Sonst aus (Akku).",
             tint: Theme.warning),
        Item(title: "Magnetometer / Kompass", systemImage: "location.north.line",
             role: "Nicht genutzt: bringt für Strecke und Tempo nichts und wird von Liftstützen gestört.",
             tint: Theme.textTertiary),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ForEach(items) { item in
                HStack(alignment: .top, spacing: Spacing.m) {
                    IconBadge(systemImage: item.systemImage, tint: item.tint, size: 28)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                        Text(item.role).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

#Preview {
    NavigationStack { SensorLabView() }
        .environment(AppEnvironment.preview)
        .preferredColorScheme(.dark)
}
