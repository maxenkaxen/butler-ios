import AVFoundation
import Foundation

struct CallPair: Equatable {
    let question: String
    let answer: String
}

struct CallReply: Decodable {
    let text: String
    let audio: Data?
}

/// Korta pauser mitt i en mening ska inte räknas som att Max pratat klart.
struct TurnSilence {
    private var lastWords = ""
    private var changed: TimeInterval = 0
    private var sound: TimeInterval = 0

    mutating func ready(_ words: String, level: Double, at time: TimeInterval) -> Bool {
        if words != lastWords {
            lastWords = words
            changed = time
        }
        if level > 0.32 { sound = time }
        guard !words.isEmpty else { return false }
        let stable = time - changed
        return stable >= 1.15 && (time - sound >= 0.85 || stable >= 3.5)
    }
}

/// En spelare per svar gör att en sen ljudsignal aldrig kan avsluta nästa tur.
@MainActor
final class CallAudio: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var finished: (() -> Void)?
    private var progress: ((Double, Bool) -> Void)?
    private var meter: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var words = ""
    private let level: Level

    init(level: Level) {
        self.level = level
        super.init()
        synth.delegate = self
    }

    func play(_ reply: CallReply, progress: @escaping (Double, Bool) -> Void, done: @escaping () -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try session.setActive(true)
        words = reply.text
        self.progress = progress
        finished = done
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(110)) } catch { return }
            self?.complete()
        }
        if let data = reply.audio, let sound = try? AVAudioPlayer(data: data), sound.duration > 0 {
            sound.delegate = self
            sound.isMeteringEnabled = true
            player = sound
            if sound.play() {
                meter = Task { [weak self] in
                    while !Task.isCancelled {
                        self?.measure()
                        do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    }
                }
                return
            }
        }
        speakLocally()
    }

    private func measure() {
        guard let player else { return }
        player.updateMeters()
        progress?(min(1, (player.currentTime + 0.26) / player.duration), false)
        level.set(max(0, min(1, (Double(player.averagePower(forChannel: 0)) + 42) / 34)))
    }

    private func speakLocally() {
        meter?.cancel()
        player?.delegate = nil
        player?.stop()
        player = nil
        progress?(0, true)
        let phrase = AVSpeechUtterance(string: words)
        phrase.voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "sv-SE" }.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "sv-SE")
        synth.speak(phrase)
    }

    func stop() {
        finished = nil
        progress = nil
        timeout?.cancel()
        meter?.cancel()
        synth.stopSpeaking(at: .immediate)
        player?.delegate = nil
        player?.stop()
        player = nil
        level.set(0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func complete() {
        guard let done = finished else { return }
        stop()
        done()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.finished != nil, self.player != nil else { return }
            if flag { self.complete() } else { self.speakLocally() }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            if self.finished != nil, self.player != nil { self.speakLocally() }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                                       utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.finished != nil else { return }
            let end = Double(NSMaxRange(range))
            self.progress?(min(1, end / Double(max(1, self.words.utf16.count))), true)
            self.level.set(min(0.9, 0.22 + Double(range.length) * 0.07))
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.complete() }
    }
}
