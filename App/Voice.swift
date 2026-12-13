import AppIntents
import AVFoundation
import Speech
import SwiftUI

/// Det här kör action button. Appen öppnas och lyssnar direkt, och samma knapp skickar när Max är klar.
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Prata med Butlern"
    static let description = IntentDescription("Öppnar Butlern och lyssnar direkt. Kör igen för att skicka.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        // Mikrofonen får inte slås på förrän appen faktiskt syns.
        for _ in 0..<40 where UIApplication.shared.applicationState != .active {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if Voice.shared.state == .listening { Voice.shared.finish() } else { Voice.shared.start(from: nil) }
        return .result()
    }
}

struct ButlernShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkIntent(), phrases: ["Prata med \(.applicationName)"], shortTitle: "Prata med Butlern", systemImageName: "mic.fill")
    }
}

/// Orden som har hörts. Taligenkänningen skriver om sig själv hela tiden och börjar ibland om från noll efter en paus.
struct Transcript {
    private var done: [String] = []
    private var current: [String] = []
    var words: [String] { done + current }

    private static func bare(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// closes: igenkänningen är klar med den här meningen.
    mutating func hear(_ text: String, closes: Bool) {
        let new = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !new.isEmpty else { return }
        let start = done.prefix(3).map(Self.bare)
        if !done.isEmpty, new.count >= done.count, new.prefix(start.count).map(Self.bare) == start { done = [] }
        current = new
        if closes {
            done += current
            current = []
        }
    }
}

/// Gör ljudstyrkan till 0–1 och anpassar sig efter rummet och hur högt Max pratar.
struct Loudness {
    private var quiet = -48.0
    private var loud = -26.0

    mutating func level(rms: Float) -> Double {
        let db = 20 * log10(Double(max(rms, 0.000_001)))
        quiet += (db < quiet ? 0.25 : 0.003) * (db - quiet)
        quiet = min(-34, max(-72, quiet))
        loud = max(db, loud - 0.05, quiet + 18)
        return min(1, max(0, (db - quiet - 6) / (loud - quiet - 6)))
    }
}

/// Skrivs av ljudtråden och läses av flocken.
final class Level: @unchecked Sendable {
    private let lock = NSLock()
    private var loudness = Loudness()
    private var current = 0.0

    var value: Double { lock.withLock { current } }
    func set(_ value: Double) { lock.withLock { current = value } }
    func reset() { lock.withLock { current = 0; loudness = Loudness() } }
    func hear(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        lock.withLock { current = loudness.level(rms: rms) }
    }
}

@MainActor @Observable
final class Voice {
    static let shared = Voice()

    enum State { case off, listening, sent }
    private(set) var state = State.off
    private(set) var words: [String] = []
    /// Det som hann sägas om appen försvann mitt i. Hamnar i skrivfältet.
    var leftover: String?
    var problem: String?
    /// Var flocken flyger ut. Nil är action button på mobilens sida.
    private(set) var source: CGPoint?
    @ObservationIgnored let level = Level()

    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    /// Räknas upp för varje samtal, så att sena ord från förra gången inte hamnar i det nya.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var heardAll = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var demo: Task<Void, Never>?

    var text: String { words.joined(separator: " ") }

    private init() {
        // Ett samtal eller ett alarm tar mikrofonen. Orden som hann höras läggs i skrivfältet.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { Voice.shared.leave() }
        }
    }

    func start(from source: CGPoint?) {
        guard state == .off, !starting else { return }
        guard Keychain.load() != nil else { return }
        starting = true
        problem = nil
        Task {
            defer { starting = false }
            guard await Self.allowed() else {
                problem = "Butlern får inte använda mikrofonen. Slå på Mikrofon och Taligenkänning för Butlern i Inställningar."
                return
            }
            begin(from: source)
            do { try listen() } catch {
                stop()
                state = .off
                problem = "Mikrofonen gick inte att starta. Försök igen."
            }
        }
    }

    private func begin(from source: CGPoint?) {
        session += 1
        Speaker.shared.stop()
        self.source = source
        transcript = Transcript()
        words = []
        level.reset()
        finishing = false
        heardAll = false
        state = .listening
    }

    private func listen() throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "sv-SE")), recognizer.isAvailable else { throw CancellationError() }
        self.recognizer = recognizer
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .default, options: .duckOthers)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        // Finns svenska i telefonen så lämnar ljudet den aldrig.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request

        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CancellationError() }
        engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(request, level))
        self.engine = engine
        engine.prepare()
        try engine.start()

        let session = session
        recognition = recognizer.recognitionTask(with: request, resultHandler: Self.results { [weak self] text, closes, ended in
            self?.heard(text, closes: closes, ended: ended, session: session)
        })
    }

    // De här två körs utanför huvudtråden och får därför inte höra till den.
    nonisolated private static func tap(_ request: SFSpeechAudioBufferRecognitionRequest, _ level: Level) -> AVAudioNodeTapBlock {
        { buffer, _ in
            request.append(buffer)
            level.hear(buffer)
        }
    }

    nonisolated private static func results(_ heard: @escaping @MainActor (String?, Bool, Bool) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let closes = result?.speechRecognitionMetadata != nil || result?.isFinal == true
            let ended = error != nil || result?.isFinal == true
            Task { @MainActor in heard(text, closes, ended) }
        }
    }

    nonisolated private static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func heard(_ text: String?, closes: Bool, ended: Bool, session: Int) {
        guard session == self.session, state == .listening else { return }
        if let text {
            transcript.hear(text, closes: closes)
            words = transcript.words
        }
        guard ended else { return }
        heardAll = true
        // Igenkänningen gav upp mitt i. Det som hann höras läggs i skrivfältet, bara Max bestämmer när något skickas.
        guard !finishing else { return }
        if words.isEmpty { fail() } else {
            leave()
            problem = "Jag tappade ljudet. Läs igenom och skicka själv."
        }
    }

    private func fail() {
        stop()
        state = .off
        problem = "Jag hörde inget. Försök igen."
    }

    /// Max är klar. De sista orden hinner komma in innan meddelandet skickas.
    func finish() {
        guard state == .listening, !finishing else { return }
        finishing = true
        silence()
        let session = session
        Task {
            for _ in 0..<14 where !heardAll && request != nil { try? await Task.sleep(for: .milliseconds(50)) }
            guard session == self.session, state == .listening else { return }
            stop()
            state = words.isEmpty ? .off : .sent
        }
    }

    func cancel() {
        guard state == .listening else { return }
        stop()
        state = .off
    }

    /// Appen försvann medan Max pratade.
    func leave() {
        guard state == .listening else { return }
        if !words.isEmpty { leftover = text }
        cancel()
    }

    /// Flocken har lämnat över till chatten.
    func close() {
        if state == .sent { state = .off }
    }

    private func silence() {
        demo?.cancel()
        level.set(0)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        request?.endAudio()
    }

    private func stop() {
        let used = request != nil
        silence()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        request = nil
        if used { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    /// Påhittad röst till filmen från bygget, simulatorn har ingen mikrofon.
    func playDemo(_ text: String) async {
        guard state == .off else { return }
        begin(from: nil)
        let all = text.split(separator: " ").map(String.init)
        let begin = Date.now
        demo = Task {
            while !Task.isCancelled {
                let t = Date.now.timeIntervalSince(begin)
                let beat = pow(sin(t * 8.5), 2)
                level.set(t < 1 || t > 1.4 + Double(all.count) * 0.36 ? 0 : 0.25 + 0.75 * beat)
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        try? await Task.sleep(for: .seconds(1.2))
        for word in all {
            words.append(word)
            try? await Task.sleep(for: .seconds(0.36))
        }
        try? await Task.sleep(for: .seconds(0.7))
        finish()
    }
}
