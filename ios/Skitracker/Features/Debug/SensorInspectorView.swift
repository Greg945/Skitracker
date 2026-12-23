import SwiftUI
import UIKit

/// Entwickler-Ansicht: alle wichtigen Sensordaten live, nach Sensor gruppiert.
/// Läuft eine Aufzeichnung, zeigt sie deren Sensoren (inklusive Auswertung und Akku-Steuerung);
/// sonst startet sie eigene Live-Sensoren, solange sie sichtbar ist.
struct SensorInspectorView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model = SensorDebugModel()

    private var tracking: TrackingService { environment.tracking }
    private var usesRecording: Bool { tracking.isRecording }
    private var snapshot: SensorSnapshot { usesRecording ? tracking.sensors : model.stats.sensors }

    var body: some View {
        let snap = snapshot
        List {
            Group {
                sourceSection(snap)
                gpsSection(snap)
                barometerSection(snap)
                motionSection(snap)
                imuSection(snap)
                if usesRecording { recordingSection }
                DeviceSection(permissions: environment.permissions)
            }
            .themedRow()
        }
        .appScreen()
        .navigationTitle("Sensoren live")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("sensors.screen")
        .task(id: usesRecording) {
            if usesRecording { model.stop() } else { await model.start(mode: .live, environment: environment) }
        }
        .onDisappear { model.stop() }
    }

    // MARK: Gruppen

    private func sourceSection(_ snap: SensorSnapshot) -> some View {
        Section {
            LabeledContent {
                Text(usesRecording ? "Aufzeichnung" : (model.isRunning ? "Eigene Messung" : "Gestoppt"))
                    .foregroundStyle(usesRecording || model.isRunning ? Theme.success : Theme.textSecondary)
            } label: {
                Label {
                    Text("Quelle")
                } icon: {
                    IconBadge(systemImage: usesRecording ? "record.circle" : "antenna.radiowaves.left.and.right",
                              tint: usesRecording ? Theme.danger : Theme.accent, size: 28)
                }
            }
            Text(usesRecording ? tracking.sourceName : model.sourceNames.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if let error = model.errorMessage { Text(error).foregroundStyle(Theme.danger) }
            StatGrid(columns: 3) {
                StatCell(title: "Ereignisse", value: "\(snap.eventCount)")
                    .accessibilityIdentifier("sensors.events")
                StatCell(title: "Laufzeit", value: Format.duration(Self.span(snap)))
                StatCell(title: "Zuletzt", value: snap.lastEvent.map { $0.formatted(date: .omitted, time: .standard) } ?? "–")
            }
        } footer: {
            Text(usesRecording
                 ? "Zeigt die Sensoren der laufenden Aufzeichnung, so wie die Auswertung sie bekommt (ungefiltert)."
                 : "Keine Aufzeichnung aktiv: Die Ansicht misst selbst, solange sie offen ist.")
        }
    }

    private func gpsSection(_ snap: SensorSnapshot) -> some View {
        let r = snap.location
        return Section {
            StatGroup(title: "Position", systemImage: "location.fill") {
                StatCell(title: "Breite", value: r.map { Self.coordinate($0.coordinate.latitude) } ?? "–")
                StatCell(title: "Länge", value: r.map { Self.coordinate($0.coordinate.longitude) } ?? "–")
                StatCell(title: "Höhe GPS", value: Format.altitude(r?.altitude))
                StatCell(title: "Kurs", value: r?.course.map { "\(Int($0.rounded()))°" } ?? "–")
            }
            StatGroup(title: "Tempo", systemImage: "speedometer") {
                StatCell(title: "Doppler", value: Format.speed(r?.speed))
                    .accessibilityIdentifier("sensors.speed")
                StatCell(title: "± Tempo", value: Format.speed(r?.speedAccuracy))
            }
            StatGroup(title: "Qualität", systemImage: "scope") {
                StatCell(title: "± Horizontal", value: r.map { Self.meters($0.horizontalAccuracy) } ?? "–",
                         highlight: r.map { Self.accuracyColor($0.horizontalAccuracy) })
                StatCell(title: "± Vertikal", value: r?.verticalAccuracy.map(Self.meters) ?? "–")
                StatCell(title: "Rate", value: Self.rate(snap.locationInterval))
                StatCell(title: "Alter", value: Self.seconds(snap.locationAge))
                StatCell(title: "Messungen", value: "\(snap.locationCount)")
                    .accessibilityIdentifier("sensors.locationCount")
            }
        } header: {
            Text("GPS")
        }
    }

    private func barometerSection(_ snap: SensorSnapshot) -> some View {
        let r = snap.altitude
        return Section {
            StatGrid {
                StatCell(title: "Relativ", value: r.map { Self.signedMeters($0.relativeAltitude) } ?? "–")
                StatCell(title: "Luftdruck", value: r?.pressure.map {
                    ($0 * 10).formatted(.number.precision(.fractionLength(1))) + " hPa"
                } ?? "–")
                StatCell(title: "Steigrate", value: snap.verticalSpeed.map {
                    $0.formatted(.number.precision(.fractionLength(2)).sign(strategy: .always())) + " m/s"
                } ?? "–", systemImage: "arrow.up.and.down", tint: Theme.lift)
                StatCell(title: "Rate", value: Self.rate(snap.altitudeInterval))
                StatCell(title: "Alter", value: Self.seconds(snap.altitudeAge))
                StatCell(title: "Messungen", value: "\(snap.altitudeCount)")
            }
            let v = snap.vertical
            StatGroup(title: "Höhe für die Auswertung", systemImage: "checkmark.shield") {
                StatCell(title: "Quelle", value: v.mode.map(Self.sourceName) ?? "–",
                         highlight: v.mode == .gps ? Theme.lift : nil)
                StatCell(title: "k Barometer/GPS", value: v.lastCheck.map {
                    $0.slope.formatted(.number.precision(.fractionLength(2)))
                } ?? "–")
                StatCell(title: "Restfehler", value: v.lastCheck.map { Self.meters($0.residualRMS) } ?? "–")
                StatCell(title: "Höhe", value: Format.altitude(v.altitude))
            }
            let abs = snap.absoluteAltitude
            StatGroup(title: "Höhe absolut (iPhone)", systemImage: "mountain.2") {
                StatCell(title: "Höhe", value: Format.altitude(abs?.altitude))
                StatCell(title: "± Genauigkeit", value: abs.map { Self.meters($0.accuracy) } ?? "–",
                         highlight: abs.map { Self.accuracyColor($0.accuracy) })
                StatCell(title: "Auflösung", value: abs.map { Self.meters($0.precision) } ?? "–")
                StatCell(title: "Messungen", value: "\(snap.absoluteAltitudeCount)")
            }
        } header: {
            Text("Barometer")
        } footer: {
            if !environment.settings.usesBarometer {
                Text("Das Barometer ist in den Einstellungen ausgeschaltet. Die Höhe für die Auswertung kommt aus dem GPS.")
            } else if snap.altitudeCount == 0 {
                Text("Keine Werte. Im Simulator gibt es kein Barometer.")
            } else {
                Text("k ≈ 1: Das Barometer folgt dem GPS. Unter 0,4 reagiert es nicht (z. B. dichte Tasche), dann kommt die Höhe aus dem GPS. Geprüft wird erst ab 8 m Höhenänderung. Hat es in der letzten Aufnahme nicht reagiert, beginnt die nächste gleich mit GPS.")
            }
        }
    }

    static func sourceName(_ s: AltitudeSource) -> String {
        switch s {
        case .barometer: String(localized: "Barometer")
        case .gps: String(localized: "GPS")
        }
    }

    private func imuSection(_ snap: SensorSnapshot) -> some View {
        let m = snap.motion
        return Section {
            StatGrid {
                StatCell(title: "Stoß (1 s)", value: m.map { Self.g($0.peakAcceleration) } ?? "–")
                StatCell(title: "Stärkster Stoß", value: snap.motionCount > 0 ? Self.g(snap.maxPeakAcceleration) : "–",
                         highlight: snap.maxPeakAcceleration >= 1.5 ? Theme.warning : nil)
                StatCell(title: "Vibration", value: m.map { Self.g($0.vibration) } ?? "–")
                StatCell(title: "Drehrate", value: m.map {
                    ($0.rotation * 180 / .pi).formatted(.number.precision(.fractionLength(0))) + " °/s"
                } ?? "–")
                StatCell(title: "Messungen", value: "\(snap.motionCount)")
            }
        } header: {
            Text("Beschleunigung + Gyroskop")
        } footer: {
            Text(snap.motionCount == 0
                 ? "Laufen bei der Aufzeichnung nur im Profil „Präzise“. Einzelwerte mit Kurven: Sensor-Labor."
                 : "Je Sekunde verdichtet (25 Hz). Ab etwa 1,5 g bestätigt ein Stoß den Sturz-Hinweis.")
        }
    }

    private func motionSection(_ snap: SensorSnapshot) -> some View {
        let r = snap.activity
        return Section {
            StatGrid {
                StatCell(title: "Bewegung", value: r?.kind.title ?? "–", systemImage: r?.kind.systemImage ?? "figure.stand")
                StatCell(title: "Sicherheit", value: r?.confidence.title ?? "–")
                StatCell(title: "Seit", value: snap.activitySince.map { $0.formatted(date: .omitted, time: .standard) } ?? "–")
                StatCell(title: "Meldungen", value: "\(snap.activityCount)")
            }
        } header: {
            Text("Bewegungs-Coprozessor")
        } footer: {
            if snap.activityCount == 0 { Text("Keine Werte. Im Simulator gibt es keine Bewegungssensoren.") }
        }
    }

    private var recordingSection: some View {
        let m = tracking.metrics
        let config = tracking.locationConfiguration
        return Section {
            StatGroup(title: "Auswertung", systemImage: "cpu") {
                StatCell(title: "Tempo gefiltert", value: Format.speed(m.currentSpeed))
                StatCell(title: "Höhe fusioniert", value: Format.altitude(m.currentAltitude))
                StatCell(title: "Punkte", value: "\(m.pointCount)")
                StatCell(title: "Verworfen", value: "\(m.rejectedCount)",
                         highlight: m.rejectedCount > 0 ? Theme.warning : nil)
                StatCell(title: "Abschnitt", value: tracking.currentActivity?.title ?? "–")
                StatCell(title: "Abschnitte", value: "\(tracking.segments.count)")
            }
            StatGroup(title: "Akku-Steuerung", systemImage: "battery.75percent") {
                StatCell(title: "Zustand", value: tracking.powerState.title, systemImage: tracking.powerState.systemImage)
                StatCell(title: "GPS-Genauigkeit", value: config.accuracy.title)
                StatCell(title: "Punkt alle", value: config.distanceFilter == 0 ? "jede Messung" : Self.meters(config.distanceFilter))
                StatCell(title: "Profil", value: environment.power.power.profile.title)
            }
        } header: {
            Text("Aufzeichnung")
        }
    }

    // MARK: Format

    private static func span(_ snap: SensorSnapshot) -> TimeInterval {
        guard let a = snap.firstEvent, let b = snap.lastEvent else { return 0 }
        return b.timeIntervalSince(a)
    }

    private static func g(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2))) + " g"
    }

    private static func coordinate(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(6))) + "°"
    }

    private static func meters(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + " m"
    }

    private static func signedMeters(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())) + " m"
    }

    private static func seconds(_ value: TimeInterval?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) + " s" } ?? "–"
    }

    private static func rate(_ interval: TimeInterval?) -> String {
        SensorSnapshot.rate(interval).map { $0.formatted(.number.precision(.fractionLength(1))) + " Hz" } ?? "–"
    }

    private static func accuracyColor(_ accuracy: Double) -> Color {
        accuracy <= 10 ? Theme.success : accuracy <= 30 ? Theme.warning : Theme.danger
    }
}

/// Gerät und Berechtigungen. Akkustand und Temperatur ändern sich langsam: alle 5 s neu lesen.
private struct DeviceSection: View {
    let permissions: PermissionsService

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let device = UIDevice.current
            let level = device.batteryLevel
            Section {
                StatGroup(title: "Gerät", systemImage: "iphone") {
                    StatCell(title: "Akku", value: level < 0 ? "–" : (Double(level)).formatted(.percent.precision(.fractionLength(0))),
                             detail: device.batteryState.title)
                    StatCell(title: "Stromsparen", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "An" : "Aus")
                    StatCell(title: "Temperatur", value: ProcessInfo.processInfo.thermalState.title)
                    StatCell(title: "iOS", value: device.systemVersion)
                }
                StatGroup(title: "Berechtigungen", systemImage: "lock.shield") {
                    StatCell(title: "Standort", value: permissions.location.title)
                    StatCell(title: "Genau", value: permissions.preciseLocation ? "Ja" : "Nein")
                    StatCell(title: "Bewegung", value: permissions.motionTitle)
                }
            } header: {
                Text("System")
            }
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }
}

private extension UIDevice.BatteryState {
    var title: String {
        switch self {
        case .charging: "lädt"
        case .full: "voll"
        case .unplugged: "Akku"
        default: "unbekannt"
        }
    }
}

private extension ProcessInfo.ThermalState {
    var title: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Heiß"
        case .critical: "Kritisch"
        @unknown default: "?"
        }
    }
}

private extension ActivityReading.Kind {
    var title: String {
        switch self {
        case .stationary: "Stillstand"
        case .walking: "Gehen"
        case .running: "Laufen"
        case .automotive: "Fahrzeug"
        case .cycling: "Rad"
        case .unknown: "Unbekannt"
        }
    }

    var systemImage: String {
        switch self {
        case .stationary: "figure.stand"
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .automotive: "cablecar"
        case .cycling: "bicycle"
        case .unknown: "questionmark"
        }
    }
}

private extension ActivityReading.Confidence {
    var title: String {
        switch self {
        case .low: "Niedrig"
        case .medium: "Mittel"
        case .high: "Hoch"
        }
    }
}

#Preview {
    NavigationStack { SensorInspectorView() }
        .environment(AppEnvironment.preview)
}
