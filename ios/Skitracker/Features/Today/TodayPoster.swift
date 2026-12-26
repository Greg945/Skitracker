import SwiftUI

/// „Heute“ als Plakat: Das Bild sagt, was du gerade tust (Piste, Lift, Pause), oben steht riesig die eine Zahl, die jetzt zählt.
struct TodayPoster: View {
    @Environment(AppEnvironment.self) private var environment
    /// Höhe der Kopfzeile und der Tafel darunter: Dazwischen ist das Bild frei.
    let top: CGFloat
    /// Uhr und Akku: Dort zeichnet das Plakat Himmel.
    let safeTop: CGFloat
    let bottom: CGFloat
    @State private var textHeight: CGFloat = 200
    @State private var height: CGFloat = 0

    /// Platz zwischen Kopfzeile und Tafel. Wird er knapp (kleines iPhone, viele Hinweise), schrumpft zuerst die Schrift und
    /// zuletzt verschwindet sie, damit sie nie auf dem Berg oder unter der Tafel liegt.
    private var room: CGFloat { height > 0 ? height - bottom - top : 400 }
    private var titleSize: CGFloat { min(92, max(40, (room - 90) * 0.55)) }

    private var tracking: TrackingService { environment.tracking }
    private var isRecording: Bool { tracking.state == .recording }

    private var motif: PosterScene.Motif {
        guard isRecording else { return .gondola(0.2) }
        switch tracking.currentActivity {
        case .lift: return .gondola(tracking.liftStatus?.fraction ?? 0.3)
        case .queue: return .gondola(0)
        case .pause: return .hut
        default: return .skis
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            motif.sky.ignoresSafeArea()
            GeometryReader { geo in Color.clear.onAppear { height = geo.size.height }.onChange(of: geo.size.height) { height = $1 } }
            VStack(spacing: 0) {
                PosterScene(motif: motif, clear: safeTop + top + textHeight)
                    .animation(Motion.enter, value: motif)
                Color.clear.frame(height: max(bottom, 0))
            }
            .ignoresSafeArea(edges: .top)
            text
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { textHeight = $0 }
                .padding(.top, top)
        }
    }

    @ViewBuilder
    private var text: some View {
        if isRecording { live } else if room > 110 { idle } else { Color.clear.frame(height: 0) }
    }

    // MARK: Vor dem Start

    private var idle: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(PosterText.place(environment.defaultResort?.manifest.name))
                .font(.custom(PosterFont.family, size: titleSize, relativeTo: .largeTitle).weight(.heavy)).tracking(-titleSize / 31)
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            Text(PosterText.date(.now)).font(.title2.weight(.semibold)).padding(.top, -titleSize / 9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.poster")
    }

    // MARK: Aufnahme

    private var live: some View {
        let kmh = Int((tracking.metrics.currentSpeed * 3.6).rounded())
        let lift = tracking.currentActivity == .lift ? tracking.liftStatus : nil
        return VStack(alignment: .leading, spacing: 0) {
            Text(tracking.currentActivity?.activityTitle ?? String(localized: "Aufzeichnung läuft"))
                .font(.title2.weight(.bold))
                .contentTransition(.opacity)
                .accessibilityIdentifier("today.activity")
            HStack(alignment: .center, spacing: Spacing.l) {
                Text("\(lift.map { Int(($0.remaining / 60).rounded(.up)) } ?? kmh)")
                    .font(.custom(PosterFont.family, size: 172, relativeTo: .largeTitle).weight(.heavy)).tracking(-9)
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .contentTransition(.numericText(value: Double(kmh)))
                    .animation(Motion.quick, value: kmh)
                    .padding(.vertical, -34)   // Jost hat über und unter den Ziffern viel Luft
                VStack(alignment: .leading, spacing: 0) {
                    if let lift {
                        Text("min noch")
                        Text(environment.defaultResort?.title(forGroup: lift.key) ?? String(localized: "Lift")).lineLimit(2)
                    } else {
                        Text("km/h")
                        if let piste = tracking.currentPiste.flatMap({ environment.defaultResort?.piste(forGroup: $0) }), let ref = piste.ref, !ref.isEmpty {
                            Text("Piste \(ref)").accessibilityIdentifier("today.piste")
                        }
                    }
                    Text(Format.altitude(tracking.metrics.currentAltitude)).monospacedDigit()
                }
                .font(.title2.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.6)
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 128)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.poster")
    }
}

/// Plakattexte: ein Ort, ein Datum, eine Anzahl.
enum PosterText {
    /// „Silvretta Arena Ischgl–Samnaun“ wird zu „Ischgl“: Auf ein Plakat passt ein Ort.
    static func place(_ resort: String?) -> String {
        guard let resort, !resort.isEmpty else { return String(localized: "Skitag") }
        return resort.contains("Ischgl") ? "Ischgl" : resort
    }

    static func date(_ date: Date, year: Bool = true) -> String {
        let f = Date.FormatStyle.dateTime.day().month(.wide).locale(Locale(identifier: "de_AT"))
        return date.formatted(year ? f.year() : f)
    }

    static func count(_ n: Int) -> String {
        let words = ["Kein", "Ein", "Zwei", "Drei", "Vier", "Fünf", "Sechs", "Sieben", "Acht", "Neun", "Zehn", "Elf", "Zwölf"]
        return "\(words.indices.contains(n) ? words[n] : "\(n)") \(n == 1 || n == 0 ? "Plakat" : "Plakate")"
    }
}
