import Observation
import SwiftUI

/// Experiment „Hangneigung“: iPhone flach auf den Schnee legen, die App zeigt Winkel, Gefälle in
/// Prozent und wie die Piste bei diesem Gefälle eingestuft wäre. Nutzt die Schwerkraft-Richtung
/// aus `CMDeviceMotion` (Beschleunigung und Gyroskop fusioniert), geglättet über etwa eine halbe Sekunde.
struct InclinometerView: View {
    @State private var model = InclinometerModel()

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                gauge
                Button {
                    model.isHeld.toggle()
                } label: {
                    Label(model.isHeld ? "Weiter messen" : "Wert festhalten",
                          systemImage: model.isHeld ? "play.fill" : "pause.fill")
                }
                .buttonStyle(GlowButtonStyle())
                .accessibilityIdentifier("incline.hold")
                instructions
            }
            .padding(Spacing.l)
        }
        .appScreen()
        .navigationTitle("Hangneigung")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("incline.screen")
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }

    private var gauge: some View {
        let degrees = model.degrees
        let percent = degrees.map { Inclinometer.percent(degrees: $0) }
        let rating = percent.map { Inclinometer.rating(percent: $0) }
        return VStack(spacing: Spacing.m) {
            ZStack {
                SlopeShape(degrees: degrees ?? 0)
                    .fill(Theme.iceGradient)
                    .opacity(0.25)
                SlopeShape(degrees: degrees ?? 0)
                    .stroke(Theme.accentGradient, lineWidth: 3)
            }
            .frame(height: 120)
            .animation(.easeOut(duration: 0.15), value: degrees ?? 0)
            Text(degrees.map { LabFormat.number($0, digits: 1) + "°" } ?? "–")
                .appText(.hero)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("incline.degrees")
            HStack(spacing: Spacing.l) {
                StatCell(title: "Gefälle", value: percent.map { $0.isFinite ? LabFormat.number($0, digits: 0) + " %" : "–" } ?? "–")
                StatCell(title: "Wäre", value: rating?.title ?? "–")
            }
            if let rating {
                HStack(spacing: Spacing.s) {
                    PisteDot(color: rating.difficulty.mapColor, size: 14)
                    Text(rating.explanation).font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            if model.isSimulated {
                Label("Simulator: künstliche Werte", systemImage: "wand.and.rays")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.warning)
            }
            if let error = model.errorMessage {
                Text(error).font(.footnote).foregroundStyle(Theme.danger)
            }
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionTitle(title: "So geht's", systemImage: "info.circle")
            Text("Lege das iPhone flach auf den Schnee, am besten auf einen Skistock oder Ski in Falllinie. Der Wert gilt für die steilste Richtung, die Drehung des iPhones auf dem Hang spielt keine Rolle.")
            Text("Pisten in Österreich: blau bis etwa 25 % Gefälle, rot bis 40 %, schwarz darüber. Die Einstufung hängt aber vom steilsten Stück ab, nicht von einer Stelle.")
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Glättet die Schwerkraft-Richtung und veröffentlicht höchstens 10× pro Sekunde.
@Observable
final class InclinometerModel {
    private(set) var degrees: Double?
    private(set) var isSimulated = false
    private(set) var errorMessage: String?
    var isHeld = false

    @ObservationIgnored private let reader = LabSensorReader()
    @ObservationIgnored private var gravity: (Double, Double, Double)?
    @ObservationIgnored private var lastPublish = Date.distantPast

    func start() {
        reader.onSample = { [weak self] _, v in self?.add(v) }
        reader.start(.gravity, rate: 50)
        isSimulated = reader.isSimulated
        errorMessage = reader.errorMessage
    }

    func stop() { reader.stop() }

    private func add(_ v: [Double]) {
        guard v.count >= 3, !isHeld else { return }
        let k = 0.15   // bei 50 Hz ≈ 0,1 s Zeitkonstante je Schritt, ≈ 0,5 s insgesamt
        if let g = gravity {
            gravity = (g.0 + k * (v[0] - g.0), g.1 + k * (v[1] - g.1), g.2 + k * (v[2] - g.2))
        } else {
            gravity = (v[0], v[1], v[2])
        }
        guard Date.now.timeIntervalSince(lastPublish) >= 0.1, let g = gravity else { return }
        lastPublish = .now
        degrees = Inclinometer.slopeDegrees(gravityX: g.0, y: g.1, z: g.2)
    }
}

/// Hang im gemessenen Winkel als Fläche.
private struct SlopeShape: Shape {
    var degrees: Double
    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let angle = min(max(degrees, 0), 80) * .pi / 180
        let drop = min(rect.height, rect.width * tan(angle))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY - drop))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private extension Inclinometer.Rating {
    var title: String {
        switch self {
        case .blue: "Blau"
        case .red: "Rot"
        case .black: "Schwarz"
        }
    }

    var explanation: String {
        switch self {
        case .blue: "Leicht: bis 25 % Gefälle"
        case .red: "Mittel: 25–40 % Gefälle"
        case .black: "Schwer: über 40 % Gefälle"
        }
    }

    var difficulty: PisteDifficulty {
        switch self {
        case .blue: .easy
        case .red: .intermediate
        case .black: .advanced
        }
    }
}

#Preview {
    NavigationStack { InclinometerView() }
        .preferredColorScheme(.dark)
}
