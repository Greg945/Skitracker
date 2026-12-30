import AVFoundation
import AVKit
import Combine
import SwiftUI
import UIKit

/// Ein Clip: Video, passende Abfahrt, Angaben, Auswertung.
struct CoachClipView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var speed: Float = 1
    @State private var ride: CoachService.Ride?
    @State private var searching = true
    @State private var shift = 0.0
    @State private var data: RideData?
    @State private var deletes = false
    @State private var editsKey = false
    @State private var choosesFriend = false
    @State private var shared: SharedFile?
    let id: String

    /// Neu suchen, wenn die Uhr verglichen oder der Schalter umgelegt wurde.
    private struct Search: Equatable {
        var clock: ClockOffset?
        var wanted: Bool?
    }

    private struct SharedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        let coach = environment.coach
        PageScroll(spacing: Spacing.m) {
            if let entry = coach.entry(id) {
                VideoPlayer(player: player)
                    .frame(height: 300)
                    .clipShape(.rect(cornerRadius: Radius.l))
                GroupPicker(selection: $speed, options: [(0.25, "¼ Tempo"), (0.5, "½ Tempo"), (1, "Normal")])
                if let data, !data.points.isEmpty { BarLine(player: player, data: data) }
                if !entry.received, !entry.isPlainVideo { DeliveryCard(entry: entry) { choosesFriend = true } }
                if let report = entry.report {
                    CoachReportView(entry: entry, report: report, jump: jump)
                    if let measured = entry.data { MeasuredCard(data: measured, duration: entry.header.duration) }
                }
                if entry.isPlainVideo { trackingSwitch(entry) }
                if entry.wantsRide { rideCard(entry) }
                if ride != nil, data != nil { syncCard(entry) }
                AnalyzeCard(entry: entry, ride: ride, editKey: { editsKey = true })
                if ride == nil, !searching, !entry.isPlainVideo, entry.delivery?.sent != true {
                    Button { share(entry) } label: { Label("Clip schicken", systemImage: "square.and.arrow.up") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
        .appScreen()
        .navigationTitle(coach.entry(id)?.title ?? "Clip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let entry = coach.entry(id), !entry.isPlainVideo {
                    Button("Clip schicken", systemImage: "square.and.arrow.up") { share(entry) }
                        .accessibilityIdentifier("coach.share")
                }
                Button("Clip löschen", systemImage: "trash") { deletes = true }
            }
        }
        .confirmationDialog("Clip löschen?", isPresented: $deletes, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                player.pause()
                coach.delete(id)
                dismiss()
            }
        } message: { Text("Das Video und die Auswertung sind dann auf diesem iPhone weg.") }
        .confirmationDialog("Wer fährt im Clip?", isPresented: $choosesFriend, titleVisibility: .visible) {
            ForEach(environment.crewLive.friends) { friend in Button(friend.name) { coach.send(id, to: friend.id) } }
        }
        .sheet(isPresented: $editsKey) { CoachKeySheet() }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .onAppear {
            shift = coach.entry(id)?.shift ?? 0
            if player.currentItem == nil { player.replaceCurrentItem(with: AVPlayerItem(url: coach.video(id))) }
        }
        .onDisappear { player.pause() }
        .onChange(of: speed) {
            player.defaultRate = speed
            if player.rate > 0 { player.rate = speed }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
            player.seek(to: .zero)
            player.play()
        }
        .task { await coach.syncClock() }
        .task(id: Search(clock: coach.clock, wanted: coach.entry(id)?.wantsRide)) { await findRide() }
        .onChange(of: shift) { refreshData() }
    }

    private func findRide() async {
        guard let entry = environment.coach.entry(id) else { return }
        searching = true
        let found = await environment.coach.ride(for: entry)
        guard !Task.isCancelled else { return }
        ride = found
        searching = false
        refreshData()
    }

    private func refreshData() {
        guard var entry = environment.coach.entry(id) else { return }
        entry.shift = shift
        data = ride?.data(clipStart: environment.coach.startHere(entry), header: entry.header)
    }

    private func jump(_ t: Double) {
        player.seek(to: CMTime(seconds: max(0, t - 0.5), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    private func share(_ entry: CoachEntry) {
        Task { if let url = await environment.coach.shareFile(entry) { shared = SharedFile(url: url) } }
    }

    /// Normales Video: Messwerte nur auf Wunsch, denn oft fährt darauf jemand anderer.
    private func trackingSwitch(_ entry: CoachEntry) -> some View {
        Toggle(isOn: Binding(get: { entry.wantsRide }, set: { on in
            if !on { ride = nil; data = nil }
            environment.coach.setUsesTracking(on, for: id)
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Meine Messwerte dazunehmen").fontWeight(.semibold).foregroundStyle(Theme.textPrimary)
                CoachNote(entry.recordedText.map { "Aufgenommen am \($0). Nur einschalten, wenn du selbst im Video fährst." } ?? "In diesem Video steht keine Aufnahmezeit. Es wird nur nach dem Bild ausgewertet.")
            }
        }
        .tint(Theme.cobalt)
        .disabled(entry.recordedAt == nil)
        .card()
        .accessibilityIdentifier("coach.tracking")
    }

    private func rideCard(_ entry: CoachEntry) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(searching ? "Passende Abfahrt wird gesucht …" : ride?.title ?? "Keine passende Abfahrt auf diesem iPhone").fontWeight(.semibold)
            if !searching {
                if let ride {
                    if ride.fused == nil {
                        CoachNote("Nur das Tempo ist da, keine Schwungdaten. Dafür braucht es beim Fahren das Akku-Profil „Technik“ oder „Maximal“. Läuft der Skitag noch, kommen die Schwünge meist erst im Lift dazu.")
                    } else if let piste = ride.piste {
                        CoachNote(piste)
                    }
                } else if entry.isPlainVideo {
                    CoachNote("Zur Aufnahmezeit hat dieses iPhone keine Abfahrt aufgezeichnet. Ausgewertet wird dann nur das Bild.")
                } else {
                    CoachNote((entry.delivery.map { "Die Messwerte hat \($0.name)." } ?? "Schick den Clip dem, der gefahren ist.") + " Auswerten geht auch hier, dann aber nur mit dem Video und ohne Messwerte.")
                }
                if entry.isPlainVideo {
                    if ride != nil { CoachNote("Die Uhrzeit im Video kann etwas danebenliegen. Prüf unten, ob Video und Messwerte zusammenpassen.") }
                } else if entry.header.uncertainty == nil {
                    CoachNote("Die Uhr des filmenden Handys war nicht abgeglichen. Prüf unten, ob Video und Messwerte zusammenpassen.")
                }
            }
        }
        .foregroundStyle(Theme.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func syncCard(_ entry: CoachEntry) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                Text("Passt der Schwung zum Bild?").fontWeight(.semibold)
                Spacer()
                Text(shift.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())) + " s").monospacedDigit().foregroundStyle(Theme.textSecondary)
            }
            CoachNote("Lass das Video langsam laufen und vergleiche es mit der Zeile darunter. Schieb nach rechts, wenn die Messwerte zu früh kommen.")
            Slider(value: $shift, in: entry.isPlainVideo ? -10...10 : -3...3, step: 0.1) { Text("Verschiebung") } onEditingChanged: { editing in
                if !editing { environment.coach.setShift(shift, for: id) }
            }
            .accessibilityIdentifier("coach.shift")
            if entry.report != nil, abs(shift - entry.shift) > 0.01 { CoachNote("Danach noch einmal auswerten.") }
        }
        .foregroundStyle(Theme.textPrimary)
        .card()
    }
}

/// Clip geht von selbst über die Crew: Stand, oder nachträglich jemanden wählen.
private struct DeliveryCard: View {
    @Environment(AppEnvironment.self) private var environment
    let entry: CoachEntry
    let choose: () -> Void

    var body: some View {
        let exchange = environment.coach.exchange, hasFriends = !environment.crewLive.friends.isEmpty
        if let d = entry.delivery {
            let part = exchange.sending[entry.id]
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(title(d, part)).fontWeight(.semibold).foregroundStyle(Theme.textPrimary)
                if let part, d.isWaiting {
                    ProgressView(value: min(1, max(0, part))).tint(Theme.cobalt)
                    CoachNote(part > 0 ? "\(Int((part * 100).rounded())) %" : "Das Video wird verkleinert …")
                } else {
                    CoachNote(detail(d, exchange))
                    HStack(spacing: Spacing.l) {
                        if d.isWaiting, exchange.waitingFor != nil { Button("Jetzt versuchen") { environment.coach.exchangeClips(force: true) } }
                        if hasFriends { Button("Jemand anderem schicken", action: choose) }
                    }
                    .foregroundStyle(Theme.accentText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .accessibilityIdentifier("coach.delivery")
        } else if hasFriends {
            Button(action: choose) { Label("An einen Freund schicken", systemImage: "paperplane.fill") }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("coach.send")
        }
    }

    private func title(_ d: ClipDelivery, _ part: Double?) -> String {
        if d.sent { return "An \(d.name) geschickt" }
        if d.problem != nil { return "Nicht verschickt" }
        return part == nil ? "Wartet noch, für \(d.name)" : "Geht gerade an \(d.name)"
    }

    private func detail(_ d: ClipDelivery, _ exchange: ClipExchange) -> String {
        if d.sent { return "Der Clip kommt von selbst an, sobald \(d.name) Skitracker offen hat oder einen Skitag aufzeichnet und Netz hat." }
        if let problem = d.problem { return problem }
        switch exchange.waitingFor {
        case .offline: return "Gerade kein Netz. Es geht von selbst weiter."
        case .unsupported: return "Der Crew-Server kann noch keine Clips. Es geht von selbst weiter, sobald er aktualisiert ist. Bis dahin kannst du den Clip oben teilen."
        case .full: return "Auf dem Crew-Server warten zu viele Clips. Es geht weiter, sobald deine Freunde ihre abgeholt haben."
        case .interrupted: return "Es geht weiter, sobald Skitracker wieder offen ist."
        case nil: return "Gleich geht es los."
        default: return "Der Crew-Server antwortet gerade nicht richtig. Es wird von selbst weiter versucht."
        }
    }
}

/// Messwerte zum Bild, das gerade zu sehen ist.
private struct BarLine: View {
    let player: AVPlayer
    let data: RideData
    @State private var time = 0.0

    var body: some View {
        Text(data.bar(at: time))
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .task {
                while !Task.isCancelled {
                    let now = player.currentTime().seconds
                    if now.isFinite { time = now }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
    }
}

/// Angaben für Gemini, Start und Stand der Auswertung.
private struct AnalyzeCard: View {
    @Environment(AppEnvironment.self) private var environment
    let entry: CoachEntry
    let ride: CoachService.Ride?
    let editKey: () -> Void
    @State private var context = CoachContext()
    private static let levels: [(value: String, title: String)] = CoachContext.levels.map { (value: $0, title: $0) }
    private static let snow: [(value: String?, title: String)] = [(value: nil, title: "Egal")] + CoachContext.snowTypes.map { (value: Optional($0), title: $0) }

    var body: some View {
        let coach = environment.coach
        VStack(alignment: .leading, spacing: Spacing.m) {
            SectionTitle(title: entry.report == nil ? "Auswerten" : "Noch einmal auswerten", systemImage: "sparkles")
            if case .running(let text) = coach.states[entry.id] {
                HStack(spacing: Spacing.m) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text).foregroundStyle(Theme.textPrimary)
                        CoachNote("Lass die App so lange offen.")
                    }
                    Spacer(minLength: 0)
                    Button("Abbrechen") { coach.cancel(entry.id) }.foregroundStyle(Theme.accentText)
                }
                .card()
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            } else {
                if case .failed(let text) = coach.states[entry.id] { Banner(text: text, systemImage: "exclamationmark.triangle.fill") }
                questions
                Button { if coach.hasKey { coach.analyze(entry.id, context: context, ride: ride) } else { editKey() } } label: {
                    Label(coach.hasKey ? "Auswerten" : "Gemini-Schlüssel eintragen", systemImage: "sparkles")
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("coach.analyze")
                CoachNote((entry.isPlainVideo && ride == nil
                    ? "Das Video (ohne Ton) und deine Angaben gehen dafür an Google. Es gibt keine Messwerte dazu, Gemini urteilt nur nach dem Bild."
                    : "Video, Schwungdaten, Piste und Notiz gehen dafür an Google, dein genauer Standort nicht.") + " Skitracker löscht das Video dort gleich nach der Auswertung.")
            }
        }
        .onAppear { context = entry.context ?? coach.lastContext }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            GroupPicker(selection: $context.snowboard, options: [(true, "Snowboard"), (false, "Ski")])
            if context.snowboard { GroupPicker(selection: $context.regular, options: [(true, "Links vorne"), (false, "Rechts vorne")]) }
            GroupPicker(selection: $context.level, options: Self.levels)
            GroupPicker(selection: $context.snow, options: Self.snow)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Was probierst du gerade?").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                TextField("z. B. Ich probiere gerade zu carven", text: $context.note, axis: .vertical)
                    .lineLimit(2...5)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(Spacing.m)
                    .background(Theme.field, in: .rect(cornerRadius: Radius.m))
                    .onChange(of: context.note) { if context.note.count > CoachContext.maxNote { context.note = String(context.note.prefix(CoachContext.maxNote)) } }
                    .accessibilityIdentifier("coach.note")
            }
        }
        .card()
    }
}

/// Technikseite: Was Gemini zur Fahrt sagt.
private struct CoachReportView: View {
    @Environment(AppEnvironment.self) private var environment
    let entry: CoachEntry
    let report: CoachReport
    let jump: (Double) -> Void

    var body: some View {
        Text(report.summary)
            .appText(.headline)
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(fill: Theme.cobaltSoft)
        if report.visibility == "poor" {
            Banner(text: String(localized: "Man sieht dich im Video kaum. Nimm die Tipps nur als Vermutung und filmt beim nächsten Mal näher."), systemImage: "eye.slash.fill")
        }
        if !report.mistakes.isEmpty {
            SectionTitle(title: "Daran arbeiten", systemImage: "wrench.adjustable.fill")
            ForEach(report.mistakes, id: \.self) { point($0) }
        }
        if !report.positives.isEmpty {
            SectionTitle(title: "Das klappt schon", systemImage: "hand.thumbsup.fill")
            ForEach(report.positives, id: \.self) { point($0) }
        }
        if !report.nextRun.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SectionTitle(title: "Bei der nächsten Abfahrt", systemImage: "flag.fill")
                Text(report.nextRun).foregroundStyle(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
        if !report.notVisible.isEmpty { CoachNote("Nicht zu erkennen: " + report.notVisible.joined(separator: ", ")) }
        CoachNote("Die KI kann sich irren und ersetzt keinen Lehrer.")
    }

    private func point(_ p: CoachPoint) -> some View {
        let vote = entry.feedback[p.title]
        return VStack(alignment: .leading, spacing: Spacing.s) {
            Text(p.title).appText(.headline)
            Text(p.detail)
            if let tip = p.tip, !tip.isEmpty { Text(tip).fontWeight(.semibold) }
            if !p.times.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Spacing.l) {
                        ForEach(p.times, id: \.self) { t in
                            Button { jump(t) } label: { Label(t.formatted(.number.precision(.fractionLength(1))) + " s", systemImage: "play.fill") }
                                .frame(minHeight: 44)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .foregroundStyle(Theme.accentText)
            }
            if let drill = p.drill.flatMap(SnowboardCourse.drill) {
                NavigationLink { DrillView(drill: drill) } label: { Label("Übung: \(drill.title)", systemImage: "graduationcap.fill") }
                    .foregroundStyle(Theme.accentText)
            }
            HStack(spacing: Spacing.m) {
                Text("\(p.evidenceText), \(p.confidenceText)")
                Spacer(minLength: 0)
                Text("Stimmt das?")
                voteButton("Stimmt", "hand.thumbsup.fill", vote == true ? Theme.success : Theme.quiet) { environment.coach.vote(p.title, true, for: entry.id) }
                voteButton("Stimmt nicht", "hand.thumbsdown.fill", vote == false ? Theme.danger : Theme.quiet) { environment.coach.vote(p.title, false, for: entry.id) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
        }
        .foregroundStyle(Theme.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func voteButton(_ title: String, _ image: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: image).foregroundStyle(tint).frame(width: 36, height: 44) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }
}

/// Was die App selbst gemessen hat, getrennt vom Urteil der KI.
private struct MeasuredCard: View {
    let data: RideData
    let duration: Double
    @State private var chart: UIImage?

    var body: some View {
        if data.points.count >= 2 {
            SectionTitle(title: "Von der App gemessen", systemImage: "gauge.with.dots.needle.67percent")
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let chart { Image(uiImage: chart).resizable().scaledToFit().accessibilityLabel("Tempo und Kurvenlage über die Zeit") }
                if !data.turns.isEmpty { row("Schwünge im Video", "\(data.turns.count)") }
                if let all = lean(nil) { row("Kurvenlage im Schnitt", all) }
                if let left = lean(true) { row("Kurvenlage links", left) }
                if let right = lean(false) { row("Kurvenlage rechts", right) }
                if let top = data.points.filter({ $0.t >= 0 && $0.t <= duration }).map(\.speed).max() { row("Höchstes Tempo", "\(Int(top.rounded())) km/h") }
            }
            .foregroundStyle(Theme.textPrimary)
            .card()
            .task(id: data) { chart = CoachVideo.chart(data, duration: duration) }
        }
    }

    private func lean(_ left: Bool?) -> String? {
        let values = data.turns.filter { !$0.uncertain && (left == nil || $0.left == left) }.map(\.lean)
        return values.isEmpty ? nil : "\(Int((values.reduce(0, +) / Double(values.count)).rounded()))°"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.subheadline)
    }
}

/// Teilen-Menü von iOS mit der fertigen Datei.
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack { CoachClipView(id: "preview") }
        .environment(AppEnvironment.preview)
}
