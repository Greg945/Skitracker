import SwiftUI

/// Eine Übung: Animation, Schritte, häufige Fehler, echtes Video und „Sitzt“. „Weiter“ tauscht die Übung auf derselben Seite.
struct DrillView: View {
    @State private var drill: Drill

    init(drill: Drill) { _drill = State(initialValue: drill) }

    var body: some View {
        // Neue Übung, neuer Zustand: Animation und Scrollposition beginnen vorne.
        DrillPage(drill: drill) { drill = $0 }
            .id(drill.id)
            .background { AppBackground() }
            .navigationTitle(drill.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
    }
}

private struct DrillPage: View {
    @Environment(AppEnvironment.self) private var environment
    let drill: Drill
    let open: (Drill) -> Void

    var body: some View {
        let learn = environment.learn, drills = SnowboardCourse.drills
        let index = drills.firstIndex { $0.id == drill.id } ?? 0
        let following = index + 1 < drills.count ? drills[index + 1] : nil
        let done = learn.mastered.contains(drill.id)
        PageScroll {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Übung \(index + 1) von \(drills.count)").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                Text(drill.goal).foregroundStyle(Theme.textPrimary)
                Label(drill.terrain, systemImage: "mappin.and.ellipse").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            }
            DrillAnimationCard(drill: drill, goofy: learn.isGoofy)
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("So geht es").appText(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(drill.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                        Text("\(i + 1)").fontWeight(.heavy).monospacedDigit().foregroundStyle(Theme.accentText).frame(minWidth: 18, alignment: .leading)
                        Text(step)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .panel()
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Wenn es nicht klappt").appText(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(drill.mistakes.enumerated()), id: \.offset) { _, mistake in
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(mistake.problem).font(.subheadline.weight(.bold))
                        Text(mistake.fix).font(.subheadline).foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .panel()
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(done ? "Sitzt!" : "Sitzt die Übung?").appText(.headline).accessibilityAddTraits(.isHeader)
                Text(drill.mastered).font(.subheadline).foregroundStyle(Theme.textSecondary)
                if !done {
                    Button { withAnimation(Motion.bouncy) { learn.setMastered(drill.id, true) } } label: { Label("Ja, sitzt", systemImage: "checkmark") }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("drill.done")
                } else {
                    if let following {
                        Button("Weiter: \(following.title)") { open(following) }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("drill.next")
                    }
                    Button { withAnimation(Motion.enter) { learn.setMastered(drill.id, false) } } label: { Label("Nochmal üben", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .panel(fill: done ? Theme.markerSoft : Theme.surface)
            .sensoryFeedback(.success, trigger: done) { _, new in new }
            // Nur Ergänzung: Erklären soll die Animation, das Video braucht Netz.
            if let video = drill.video {
                PisteVideoCard(video: video, heading: "Zum Vergleich: echtes Video", label: video.title, note: drill.videoLanguage)
            }
        }
        .accessibilityIdentifier("drill.screen")
    }
}

private extension View {
    func panel(fill: Color = Theme.surface) -> some View {
        foregroundStyle(Theme.textPrimary).frame(maxWidth: .infinity, alignment: .leading).card(fill: fill)
    }
}

/// Animation mit Satz, zwei Zeichnungen, Pause, Regler, Zeitlupe und drei Ansichten.
private struct DrillAnimationCard: View {
    let drill: Drill
    let goofy: Bool
    @State private var clock = DrillClock()
    @State private var variant = 0
    @State private var view: Viewpoint
    /// „Bewegung reduzieren“: ein Standbild, das man selbst startet.
    @State private var playing = !Motion.isReduced
    @State private var slow = false
    @State private var stage: DrillStage

    init(drill: Drill, goofy: Bool) {
        self.drill = drill
        self.goofy = goofy
        _view = State(initialValue: drill.motion.bestView)
        _stage = State(initialValue: DrillStage(motion: drill.motion, view: drill.motion.bestView, goofy: goofy))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            VStack(spacing: Spacing.s) {
                if !drill.variants.isEmpty {
                    GroupPicker(selection: $variant, options: drill.variants.enumerated().map { ($0, $1.title) })
                        .accessibilityIdentifier("drill.variant")
                }
                DrillScene(stage: stage, clock: clock)
                    .frame(height: 290)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                    .background { ticker }
                DrillCaption(motion: stage.motion, clock: clock)
                HStack(spacing: Spacing.s) {
                    EdgeTile(stage: stage, clock: clock)
                    WeightTile(stage: stage, clock: clock)
                }
                controls
                GroupPicker(selection: $view, options: Viewpoint.allCases.map { ($0, $0.title) })
                    .accessibilityIdentifier("drill.view")
            }
            .card(padding: Spacing.s)
            Text("Grüne Spitze: Nose, das vordere Ende. Farbige Kante: hält im Schnee. Grüner Schuh und roter Punkt: hier steht dein Gewicht. Gepunktete Linie: dein Blick.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .onChange(of: variant) { clock.time = 0; playing = !Motion.isReduced; rebuild() }
        .onChange(of: view) { rebuild() }
        .onChange(of: goofy) { rebuild() }
    }

    private func rebuild() { stage = DrillStage(motion: drill.motions[variant], view: view, goofy: goofy) }

    /// Treibt die Uhr an, solange die Animation läuft.
    private var ticker: some View {
        TimelineView(.animation(paused: !playing)) { context in
            Color.clear.onChange(of: context.date) { old, new in
                guard playing else { return }
                // Nach einer Pause liegt das letzte Bild weit zurück: höchstens 0,1 s auf einmal.
                let next = clock.time + min(max(new.timeIntervalSince(old), 0), 0.1) * (slow ? 0.4 : 1)
                clock.time = next >= stage.motion.duration ? 0 : next
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Spacing.m) {
            Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }
                .buttonStyle(RoundIconButtonStyle())
                .accessibilityLabel(playing ? "Anhalten" : "Abspielen")
                .accessibilityIdentifier("drill.play")
            DrillSlider(duration: stage.motion.duration, clock: clock) { playing = false }
            Button { slow.toggle() } label: {
                Text("Zeitlupe")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(slow ? Theme.ink : Theme.textSecondary)
                    .padding(.horizontal, Spacing.m)
                    .frame(height: 44)
                    .background(Theme.gradient(slow ? Theme.marker : Theme.field), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(slow ? .isSelected : [])
            .accessibilityIdentifier("drill.slow")
        }
        .padding(.vertical, Spacing.xs)
    }
}

/// Was gerade passiert.
private struct DrillCaption: View {
    let motion: RiderMotion
    let clock: DrillClock

    var body: some View {
        // Immer zwei Zeilen hoch, sonst springen die Knöpfe darunter.
        Text(motion.caption(clock.time))
            .font(.callout.weight(.bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(2...3)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, Spacing.s)
            .accessibilityIdentifier("drill.caption")
    }
}

private struct DrillSlider: View {
    let duration: Double
    @Bindable var clock: DrillClock
    let onGrab: () -> Void

    var body: some View {
        Slider(value: $clock.time, in: 0...duration) { editing in if editing { onGrab() } }
            .tint(Theme.cobalt)
            .accessibilityLabel("Stelle in der Animation")
    }
}

private struct EdgeTile: View {
    let stage: DrillStage
    let clock: DrillClock

    var body: some View {
        let s = stage.motion.state(clock.time)
        DiagramTile(label: s.engaged == .heel ? "Fersenkante" : s.engaged == .toe ? "Zehenkante" : s.support == .air ? "In der Luft" : "Board flach",
                    color: s.engaged == .heel ? Theme.violetDeep : s.engaged == .toe ? Theme.accentText : Theme.textSecondary) {
            EdgeDiagram(stage: stage, clock: clock)
        }
    }
}

private struct WeightTile: View {
    let stage: DrillStage
    let clock: DrillClock

    var body: some View {
        DiagramTile(label: "Gewicht: \(weight)", color: Theme.textPrimary) { PressureDiagram(stage: stage, clock: clock) }
    }

    private var weight: String {
        let s = stage.motion.state(clock.time)
        // Bei Switch ist der Fuß am Tail vorne.
        let ahead = stage.motion.isSwitch(clock.time) ? -s.weight : s.weight
        return switch s.support {
        case .air: "keins"
        case .seat: "Po"
        case .back: "Rücken"
        case .knees: "Knie"
        case .feet: ahead > DrillStyle.loaded ? "vorne" : ahead < -DrillStyle.loaded ? "hinten" : "beide Füße"
        }
    }
}

/// Kleine Zeichnung mit ihrer Aussage darunter.
private struct DiagramTile<Drawing: View>: View {
    let label: String
    let color: Color
    @ViewBuilder let drawing: Drawing

    var body: some View {
        VStack(spacing: Spacing.xs) {
            drawing.frame(height: 68).clipped()
            Text(label).font(.footnote.weight(.bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.s)
        .background(Theme.gradient(Theme.field), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { DrillView(drill: SnowboardCourse.drills[0]) }.environment(AppEnvironment.preview)
}
