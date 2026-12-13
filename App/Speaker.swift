import AVFoundation
import Observation

/// Läser upp ett svar.
@MainActor @Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    /// Raden som läses just nu.
    private(set) var row: ChatRow.ID?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var current: ObjectIdentifier?

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ answer: ChatRow) {
        if row == answer.id { return stop() }
        stop()
        let utterance = AVSpeechUtterance(string: RichText.spoken(answer.message.text))
        // Den bästa svenska rösten som finns nedladdad på telefonen.
        utterance.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "sv-SE" }.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "sv-SE")
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? audio.setActive(true)
        current = ObjectIdentifier(utterance)
        row = answer.id
        synthesizer.speak(utterance)
    }

    func stop() {
        guard row != nil else { return }
        synthesizer.stopSpeaking(at: .immediate)
        done()
    }

    private func done() {
        row = nil
        current = nil
        // Röstläget har sitt eget ljud igång och får inte stängas av.
        if Voice.shared.state == .off { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finished = ObjectIdentifier(utterance)
        Task { @MainActor in if self.current == finished { self.done() } }
    }
}
