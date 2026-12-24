import AVFoundation
import Foundation

/// Spricht die Ansagen der Navigation. Musik läuft leiser weiter, auch bei gesperrtem iPhone, solange ein
/// Skitag aufgezeichnet wird (dann läuft die App im Hintergrund).
/// DEVICE-VERIFY: Ansage in der Tasche, mit Kopfhörern und mit Musik.
final class VoiceGuide: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `interrupts` false: erst nach der laufenden Ansage sprechen.
    func say(_ text: String, interrupts: Bool = true) {
        guard !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        // Eine neue Ansage ist immer wichtiger als der Rest der alten.
        if interrupts { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "de-AT") ?? AVSpeechSynthesisVoice(language: "de-DE")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        release()
    }

    private func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.synthesizer.isSpeaking { self.release() } }
    }
}
