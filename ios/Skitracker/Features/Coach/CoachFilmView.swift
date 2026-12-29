import AVFoundation
import SwiftUI
import UIKit

/// Kamera für den Clip. Zeigt nur, was der Fahrer später braucht: Bild, Zeit, ein Knopf.
struct CoachFilmView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var camera = CoachCamera()
    @State private var zoomBefore: CGFloat?
    /// Freund aus der Crew, der den Clip bekommt.
    let friend: CrewMember?
    /// Fertiger Clip.
    let onSaved: (String) -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch camera.access {
            case .denied: denied
            case .failed: hint("Die Kamera lässt sich nicht öffnen.")
            case .unknown: ProgressView().tint(.white)
            case .ready:
                CameraPreview(session: camera.session).ignoresSafeArea()
                    .gesture(MagnifyGesture()
                        .onChanged { value in
                            let before = zoomBefore ?? camera.zoom
                            zoomBefore = before
                            camera.setZoom(before * value.magnification)
                        }
                        .onEnded { _ in zoomBefore = nil })
            }
            VStack(spacing: Spacing.m) {
                HStack {
                    Button("Schließen", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.6), in: .circle)
                        .disabled(camera.isRecording)
                    Spacer()
                }
                if camera.access == .ready {
                    hint(camera.isRecording ? "\(Int(camera.seconds)) von \(Int(CoachCamera.maxSeconds)) s" : friend.map { "\($0.name) groß ins Bild. Zum Zoomen zwei Finger." } ?? "Vorher fragen. Zum Zoomen zwei Finger, Fahrer groß ins Bild.")
                }
                if let problem = camera.problem { Banner(text: problem, systemImage: "exclamationmark.triangle.fill") }
                Spacer()
                if camera.access == .ready { recordButton }
            }
            .padding(Spacing.l)
        }
        .statusBarHidden()
        .task {
            camera.onFinished = { file, start, length in save(file, start: start, length: length) }
            await camera.start()
        }
        .task { await environment.coach.syncClock() }
        .onAppear {
            environment.compass.start()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            camera.onFinished = nil   // hält sonst Kamera und Ansicht gegenseitig fest
            camera.stop()
            environment.compass.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: phase) {
            if phase == .active { Task { await camera.start() } } else if phase == .background { camera.stop() }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(.black.opacity(0.6), in: .rect(cornerRadius: 12))
    }

    private var denied: some View {
        VStack(spacing: Spacing.m) {
            hint("Skitracker darf die Kamera nicht benutzen. Erlaube sie in den iOS-Einstellungen.")
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(Spacing.l)
    }

    private var recordButton: some View {
        Button { camera.toggle() } label: {
            RoundedRectangle(cornerRadius: camera.isRecording ? 14 : 29)
                .fill(Theme.danger)
                .frame(width: 58, height: 58)
                .padding(9)
                .overlay { Circle().stroke(.white, lineWidth: 4) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(camera.isRecording ? "Aufnahme beenden" : "Aufnahme starten")
        .accessibilityIdentifier("coach.record")
    }

    /// Wo die Kamera steht: laufender Skitag, sonst der Kompass. Zu ungenau oder zu alt bleibt das Feld leer.
    private var place: GeoPoint? {
        if let r = environment.tracking.latestLocation, r.horizontalAccuracy <= 30, Date.now.timeIntervalSince(r.timestamp) < 30 { return r.coordinate }
        let compass = environment.compass
        guard let p = compass.location, let accuracy = compass.accuracy, accuracy <= 30, let updated = compass.updated, Date.now.timeIntervalSince(updated) < 60 else { return nil }
        return p
    }

    private func save(_ file: URL, start: Double, length: Double) {
        do {
            let entry = try environment.coach.addRecording(file, startHere: start, duration: length, place: place, friendID: friend?.id)
            dismiss()
            onSaved(entry.id)
        } catch {
            camera.problem = String(localized: "Der Clip ließ sich nicht speichern. Ist genug Speicher frei?")
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.preview?.session = session
        view.preview?.videoGravity = .resizeAspect   // zeigt genau, was im Video ist
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}

#Preview {
    CoachFilmView(friend: nil) { _ in }
        .environment(AppEnvironment.preview)
}
