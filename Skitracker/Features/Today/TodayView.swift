import SwiftUI

/// Heute: Skitag starten/stoppen und Live-Werte ansehen.
struct TodayView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmStop = false

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let profile = environment.signature.profile, profile.needsWarning() {
                        Label(profile.warningText, systemImage: "clock.badge.exclamationmark")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityIdentifier("today.signatureWarning")
                    }
                    if tracking.state == .idle {
                        idleHeader
                    } else {
                        liveMetrics
                    }
                    controls
                    if environment.weather.isAvailable { WeatherCard() }
                    footer
                }
                .padding()
                .animation(.default, value: tracking.state)
            }
            .navigationTitle("Heute")
            .sheet(item: Binding(get: { tracking.fallAlert }, set: { tracking.fallAlert = $0 })) { alert in
                FallAlertView(alert: alert) {
                    tracking.fallAlert = nil
                    FallNotifier.clear()
                }
                .presentationDetents([.large])
                .interactiveDismissDisabled()
            }
            .confirmationDialog("Skitag beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Beenden und speichern", role: .destructive) { tracking.stop() }
                    .accessibilityIdentifier("today.confirmStop")
            } message: {
                Text("Die Aufzeichnung wird gestoppt und im Verlauf gespeichert.")
            }
        }
    }

    private var idleHeader: some View {
        VStack(spacing: 8) {
            Image(systemName: "figure.skiing.downhill")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
            Text("Bereit für die Piste")
                .font(.title2.weight(.semibold))
            Text("Starte die Aufzeichnung am Morgen. Sie läuft im Hintergrund weiter, auch wenn das iPhone gesperrt ist.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 32)
    }

    private var liveMetrics: some View {
        let m = tracking.metrics
        let summary = tracking.summary
        return VStack(spacing: 12) {
            if tracking.resumedAfterRestart {
                Label("Aufzeichnung nach Neustart fortgesetzt", systemImage: "arrow.clockwise")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let activity = tracking.currentActivity {
                Label(activity.activityTitle, systemImage: activity.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(activity.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("today.activity")
            }
            MetricTile(title: "Geschwindigkeit", value: Format.speed(m.currentSpeed),
                       systemImage: "speedometer", prominent: true)
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    MetricTile(title: "Abfahrten", value: "\(summary.runs.count)", systemImage: "figure.skiing.downhill")
                        .accessibilityIdentifier("today.runs")
                    MetricTile(title: "Liftfahrten", value: "\(summary.lifts.count)", systemImage: "cablecar")
                }
                GridRow {
                    MetricTile(title: "Höchstgeschw.", value: Format.speed(m.maxSpeed), systemImage: "bolt")
                    MetricTile(title: "Ø in Bewegung", value: Format.speed(m.averageMovingSpeed), systemImage: "gauge.with.dots.needle.33percent")
                }
                GridRow {
                    MetricTile(title: "Strecke", value: Format.distance(m.distance), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .accessibilityIdentifier("today.distance")
                    MetricTile(title: "Höhe", value: Format.altitude(m.currentAltitude), systemImage: "mountain.2")
                }
                GridRow {
                    MetricTile(title: "Höhenmeter ↓", value: Format.altitude(m.descent), systemImage: "arrow.down.right")
                    MetricTile(title: "Höhenmeter ↑", value: Format.altitude(m.ascent), systemImage: "arrow.up.right")
                }
                GridRow {
                    MetricTile(title: "Zeit gesamt", value: Format.duration(m.elapsed), systemImage: "clock")
                    MetricTile(title: "In Bewegung", value: Format.duration(m.movingTime), systemImage: "figure.walk.motion")
                }
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch tracking.state {
        case .idle:
            Button {
                Task { await tracking.start() }
            } label: {
                Label("Skitag starten", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("today.start")
        case .starting:
            ProgressView("Starte …")
        case .recording:
            Button(role: .destructive) {
                confirmStop = true
            } label: {
                Label("Skitag beenden", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("today.stop")
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if let storage = environment.storageError {
                Label("Speicher nicht verfügbar, Skitage werden nicht gesichert: \(storage)",
                      systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(.red)
            }
            if let error = tracking.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if let reason = tracking.autoStopReason, tracking.state == .idle {
                Label(reason == .leftResort ? "Skitag automatisch beendet: Skigebiet verlassen"
                                            : "Skitag automatisch beendet: lange keine Bewegung",
                      systemImage: "stop.circle")
            }
            if tracking.state == .recording {
                Label("\(tracking.powerState.title) · \(environment.power.power.profile.title)",
                      systemImage: tracking.powerState.systemImage)
                    .accessibilityIdentifier("today.power")
                Text("Quelle: \(tracking.sourceName)")
                if let acc = tracking.lastAccuracy {
                    Text("GPS-Genauigkeit: ±\(Format.distance(acc))")
                }
            } else if let replay = environment.settings.replayFileName {
                Label("Testmodus: Replay „\(replay)“ statt echter Sensoren (Einstellungen)", systemImage: "play.rectangle")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
}

#Preview {
    TodayView()
        .environment(AppEnvironment.preview)
}
