import SwiftUI

/// Heute: Skitag starten/stoppen und Live-Werte ansehen.
struct TodayView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmStop = false

    private var tracking: TrackingService { environment.tracking }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let profile = environment.signature.profile, profile.needsWarning() {
                        Banner(text: profile.warningText, systemImage: "clock.badge.exclamationmark")
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("today.signatureWarning")
                    }
                    if tracking.state == .idle ? environment.settings.walkingTest : tracking.mode == .walkingTest {
                        Banner(text: String(localized: "Testmodus Gehen: Gehen zählt als Abfahrt, bergauf als Lift"),
                               systemImage: "figure.walk", tint: Theme.glowViolet)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("today.walkingTest")
                    }
                    if tracking.state == .idle {
                        idleHeader
                    } else {
                        liveMetrics
                    }
                    if tracking.state == .recording,
                       tracking.technique.hasData || environment.power.power.usesMotionSensors {
                        LiveTechniqueCard()
                    }
                    if tracking.state == .recording { LiveRunsCard() }
                    controls
                    if environment.weather.isAvailable { WeatherCard() }
                    footer
                }
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.xl)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: tracking.state)
            }
            .appScreen()
            .navigationTitle("Heute")
            .sensoryFeedback(trigger: tracking.state) { _, new in
                switch new {
                case .recording: .success
                case .idle: .impact(weight: .heavy)
                case .starting: nil
                }
            }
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
        VStack(spacing: Spacing.l) {
            ZStack {
                Circle()
                    .fill(Theme.accentGradient)
                    .frame(width: 150, height: 150)
                    .blur(radius: 40)
                    .opacity(0.7)
                ProgressRing(progress: 1, lineWidth: 6)
                    .frame(width: 140, height: 140)
                Image(systemName: "figure.skiing.downhill")
                    .font(.system(size: 62, weight: .bold))
                    .foregroundStyle(Theme.iceGradient)
            }
            .padding(.top, Spacing.s)
            VStack(spacing: Spacing.s) {
                if let resort = environment.defaultResort {
                    Label(resort.manifest.name, systemImage: "mappin.and.ellipse")
                        .appText(.eyebrow.original)
                        .foregroundStyle(Theme.accent)
                }
                Text("Bereit für die Piste")
                    .appText(.display)
                    .foregroundStyle(Theme.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Starte die Aufzeichnung am Morgen. Sie läuft im Hintergrund weiter, auch wenn das iPhone gesperrt ist.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .card(padding: Spacing.xl, radius: Radius.xl)
        .transition(.scale(scale: 0.95).combined(with: .opacity))
    }

    private var liveMetrics: some View {
        let m = tracking.metrics
        let summary = tracking.summary
        return VStack(spacing: Spacing.m) {
            if tracking.resumedAfterRestart {
                Banner(text: String(localized: "Aufzeichnung nach Neustart fortgesetzt"),
                       systemImage: "arrow.clockwise", tint: Theme.accent)
            }
            VStack(spacing: Spacing.m) {
                HStack {
                    LiveDot()
                    Text("Live").appText(.eyebrow).foregroundStyle(Theme.danger)
                    Spacer()
                    if let activity = tracking.currentActivity {
                        Label(activity.activityTitle, systemImage: activity.systemImage)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(activity.color)
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.xs + 2)
                            .background(activity.color.opacity(0.16), in: Capsule())
                            .overlay(Capsule().strokeBorder(activity.color.opacity(0.4), lineWidth: 1))
                            .contentTransition(.symbolEffect(.replace))
                            .accessibilityIdentifier("today.activity")
                    }
                }
                SpeedGauge(speed: m.currentSpeed, maxSpeed: m.maxSpeed)
                    .frame(maxWidth: 260)
                HStack(spacing: 0) {
                    heroStat("Abfahrten", "\(summary.runs.count)", Theme.run)
                        .accessibilityIdentifier("today.runs")
                    divider
                    heroStat("Lifte", "\(summary.lifts.count)", Theme.lift)
                    divider
                    heroStat("Max", Format.speed(m.maxSpeed), Theme.record)
                }
            }
            .card(padding: Spacing.l, radius: Radius.xl)

            Grid(horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
                GridRow {
                    MetricTile(title: "Strecke", value: Format.distance(m.distance),
                               systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .accessibilityIdentifier("today.distance")
                    MetricTile(title: "Ø in Bewegung", value: Format.speed(m.averageMovingSpeed),
                               systemImage: "gauge.with.dots.needle.33percent", tint: Theme.glowViolet)
                }
                GridRow {
                    MetricTile(title: "Höhenmeter ↓", value: Format.altitude(m.descent),
                               systemImage: "arrow.down.right", tint: Theme.glowPink)
                    MetricTile(title: "Höhenmeter ↑", value: Format.altitude(m.ascent),
                               systemImage: "arrow.up.right", tint: Theme.lift)
                }
                GridRow {
                    MetricTile(title: "Höhe", value: Format.altitude(m.currentAltitude),
                               systemImage: "mountain.2", tint: Theme.walk)
                    MetricTile(title: "In Bewegung", value: Format.duration(m.movingTime),
                               systemImage: "figure.walk.motion", tint: Theme.glowCyan)
                }
            }
            HStack {
                Image(systemName: "clock").foregroundStyle(Theme.accent)
                Text("Zeit gesamt").foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(Format.duration(m.elapsed)).appText(.metricSmall).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
            }
            .card(padding: Spacing.l, radius: Radius.m + 2)
            .accessibilityElement(children: .combine)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var divider: some View {
        Rectangle().fill(Theme.stroke).frame(width: 1, height: 36)
    }

    private func heroStat(_ title: LocalizedStringKey, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: Spacing.xs) {
            Text(value)
                .appText(.metric)
                .foregroundStyle(tint)
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title).appText(.eyebrow).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var controls: some View {
        switch tracking.state {
        case .idle:
            Button {
                Task { await tracking.start() }
            } label: {
                Label("Skitag starten", systemImage: "play.fill")
            }
            .buttonStyle(GlowButtonStyle())
            .accessibilityIdentifier("today.start")
        case .starting:
            ProgressView("Starte …")
                .tint(Theme.accent)
                .foregroundStyle(Theme.textSecondary)
                .padding(.vertical, Spacing.l)
        case .recording:
            Button(role: .destructive) {
                confirmStop = true
            } label: {
                Label("Skitag beenden", systemImage: "stop.fill")
            }
            .buttonStyle(GhostButtonStyle(tint: Theme.danger))
            .accessibilityIdentifier("today.stop")
        }
    }

    private var footer: some View {
        VStack(spacing: 6) {
            if let storage = environment.storageError {
                Label("Speicher nicht verfügbar, Skitage werden nicht gesichert: \(storage)",
                      systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(Theme.danger)
            }
            if let error = tracking.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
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
        .foregroundStyle(Theme.textTertiary)
        .multilineTextAlignment(.center)
    }
}

/// Pulsierender roter Punkt für „läuft gerade“.
private struct LiveDot: View {
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(Theme.danger)
            .frame(width: 8, height: 8)
            .background(Circle().fill(Theme.danger.opacity(0.4)).scaleEffect(pulse ? 2.4 : 1).opacity(pulse ? 0 : 1))
            .onAppear {
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
            }
            .accessibilityHidden(true)
    }
}

#Preview {
    TodayView()
        .environment(AppEnvironment.preview)
        .preferredColorScheme(.dark)
}
