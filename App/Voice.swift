import AppIntents
import AVFoundation
import Speech
import SwiftUI

/// Samma genväg som tidigare, så sidoknappen behöver inte ställas in på nytt.
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Prata med Butlern"
    static let description = IntentDescription("Startar ett röstsamtal med Butlern. Tryck igen för att lägga på.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        // Mikrofonen får inte slås på förrän appen faktiskt syns.
        for _ in 0..<40 where UIApplication.shared.applicationState != .active {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard UIApplication.shared.applicationState == .active else { return .result() }
        if Voice.shared.inCall { Voice.shared.hangUp() }
        else { Voice.shared.startCall() }
        return .result()
    }
}

struct ButlernShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkIntent(), phrases: ["Prata med \(.applicationName)"], shortTitle: "Prata med Butlern", systemImageName: "mic.fill")
        AppShortcut(intent: AskButlerIntent(), phrases: ["Fråga \(.applicationName)"], shortTitle: "Fråga Butlern", systemImageName: "text.bubble.fill")
    }
}

/// Orden som har hörts. Taligenkänningen skriver om sig själv hela tiden och börjar ibland om från noll efter en paus.
struct Transcript {
    private var done: [String] = []
    private var starts: [(time: TimeInterval, index: Int)] = []
    private var current: [String] = []
    var words: [String] { done + current }

    private static func bare(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// En rättning kan börja på samma ljud som en tidigare avslutad mening.
    mutating func hear(_ text: String, closes: Bool, firstSound: TimeInterval? = nil) {
        let new = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !new.isEmpty else { return }
        if let firstSound, let match = starts.firstIndex(where: { abs($0.time - firstSound) <= 0.12 }) {
            done.removeSubrange(starts[match].index...)
            starts.removeSubrange(match...)
        } else if !done.isEmpty, firstSound == nil || starts.isEmpty {
            // Äldre och preliminära resultat saknar ibland tider.
            let prefix = done.prefix(3).map(Self.bare)
            if new.count >= done.count, new.prefix(prefix.count).map(Self.bare) == prefix {
                done = []
                starts = []
            }
        }
        current = new
        if closes {
            if let firstSound { starts.append((firstSound, done.count)) }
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

enum CallVoice: String, CaseIterable, Identifiable {
    case mattias, sofie, phone
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mattias: "Mattias (AI-röst)"
        case .sofie: "Sofie (AI-röst)"
        case .phone: "Telefonens röst"
        }
    }
    var serverName: String? { self == .phone ? nil : rawValue }
}

/// En färdig fråga och ett färdigt svar som visas i samtalets skrollbara historik.
struct CallTurn: Identifiable, Equatable {
    let id: Int
    let question: String
    let answer: String
}

@MainActor @Observable
final class Voice {
    static let shared = Voice()

    enum State { case off, listening, sent, connecting, thinking, paused }
    private(set) var state = State.off
    private(set) var inCall = false
    private(set) var callNote: String?
    private(set) var retryQuestion: String?
    /// Vad Butlern gör just nu under ett samtal, t.ex. "Öppnar kalendern".
    private(set) var callDoing: String?
    /// Avslutade turer i pågående samtal, äldst först.
    private(set) var callHistory: [CallTurn] = []
    /// Frågan Butlern just nu svarar på.
    private(set) var liveQuestion: String?
    /// Butlerns pågående svar medan orden strömmar in.
    private(set) var liveAnswer = ""
    /// Id:t på chatten där det pågående samtalet sparas (antingen öppen chatt eller nyskapad).
    private(set) var savedChatId: String?
    /// Sant om samtalet startades utan en öppen tråd (från Start / Ny chatt eller en bot).
    private(set) var startedWithoutChat = false
    /// Butlerns senaste svar som ordlista (för bakåtkompatibilitet och tillgänglighet).
    private(set) var answer: [String] = []
    /// Ger chatten som samtalet ska sparas i, eller nil för att skapa en ny chatt.
    @ObservationIgnored var chatForCall: (() -> String?)?
    /// Kallas när samtalet sparats i en tråd. Andra värdet anger om appen ska öppna chatten direkt.
    @ObservationIgnored var onCallSavedChat: ((String, Bool) -> Void)?
    @ObservationIgnored private var earlier: [CallPair] = []
    /// Hela samtalet, för chatten. earlier är bara det senaste som Butlern behöver höra.
    @ObservationIgnored private var log: [CallPair] = []
    @ObservationIgnored private var saved = 0
    @ObservationIgnored private var callId = UUID().uuidString
    @ObservationIgnored private var callChat: String?
    @ObservationIgnored private var turn: Task<Void, Never>?
    @ObservationIgnored private var usingAudio = false
    @ObservationIgnored private var showingCall = false
    @ObservationIgnored private var oldIdleSetting: Bool?
    private(set) var words: [String] = []
    /// Det som hann sägas om appen försvann mitt i. Hamnar i skrivfältet.
    struct Dictation: Equatable {
        let words: String
        let project: String?
    }
    var leftover: Dictation?
    private(set) var destination: ChatDraft? {
        didSet {
            oldValue?.dictating = false
            destination?.dictating = true
        }
    }
    private let simulated = ProcessInfo.processInfo.arguments.contains("-demo")
    var problem: String?
    /// Var flocken flyger ut. Nil är action button på mobilens sida.
    private(set) var source: CGPoint?
    private(set) var project: String?
    @ObservationIgnored let level = Level()

    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    /// Ljudet startas och stängs här, utanför huvudtråden, så att animationen in i samtalet aldrig fastnar.
    nonisolated private static let audioQueue = DispatchQueue(label: "butlern.ljud", qos: .userInitiated)
    private static let swedish = SFSpeechRecognizer(locale: Locale(identifier: "sv-SE"))
    /// Räknas upp för varje samtal, så att sena ord från förra gången inte hamnar i det nya.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var heardAll = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var demo: Task<Void, Never>?

    var text: String { words.joined(separator: " ") }
    /// Det som står på skärmen: Max ord medan han pratar, annars Butlerns svar.
    var shown: [String] { inCall && words.isEmpty ? answer : words }

    private init() {
        // Ett samtal eller ett alarm tar mikrofonen. Orden som hann höras läggs i skrivfältet.
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { Voice.shared.leave() }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let change = AVAudioSession.RouteChangeReason(rawValue: raw),
                  change == .oldDeviceUnavailable || change == .newDeviceAvailable else { return }
            MainActor.assumeIsolated {
                if Voice.shared.inCall { Voice.shared.pauseCall("Ljudenheten har ändrats.") }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Voice.shared.leave() }
        }
    }

    func callVisible(_ visible: Bool) {
        showingCall = visible
        if !visible, inCall { pauseCall() }
    }

    private var canListen: Bool {
        guard UIApplication.shared.applicationState == .active else { return false }
        guard inCall else { return true }
        guard showingCall, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return false }
        return root.presentedViewController == nil
    }

    private func waitForScreen() async -> Bool {
        for _ in 0..<24 {
            if canListen { return true }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return false }
        }
        return canListen
    }

    private func keepAwake(_ on: Bool) {
        if on, oldIdleSetting == nil {
            oldIdleSetting = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        } else if !on, let oldIdleSetting {
            UIApplication.shared.isIdleTimerDisabled = oldIdleSetting
            self.oldIdleSetting = nil
        }
    }

    func startCall() {
        guard !inCall, !starting, simulated || Keychain.load() != nil else { return }
        // Sidoknappen får aldrig skicka det som Max börjat diktera med mikrofonknappen.
        if state == .listening { leave() }
        guard state == .off else { return }
        Speaker.shared.stop()
        source = nil
        project = nil
        words = []
        earlier = []
        log = []
        saved = 0
        answer = []
        callHistory = []
        liveQuestion = nil
        liveAnswer = ""
        callDoing = nil
        callId = UUID().uuidString
        let existing = chatForCall?()
        callChat = existing
        savedChatId = nil
        startedWithoutChat = existing == nil
        retryQuestion = nil
        problem = nil
        inCall = true
        resumeCall()
    }

    func resumeCall() {
        guard inCall else { return }
        endTurn()
        let current = session
        state = .connecting
        callNote = nil
        callDoing = nil
        retryQuestion = nil
        turn = Task {
            if simulated { return await sampleCall(current) }
            let shown = await waitForScreen()
            guard !Task.isCancelled, current == session, inCall else { return }
            guard shown else { return pauseCall("Tryck på Fortsätt när du vill börja.") }
            let allowed = await Self.allowed()
            guard !Task.isCancelled, current == session, inCall else { return }
            guard allowed else { return pauseCall("Tillåt mikrofon och taligenkänning i Inställningar.") }
            let activeScreen = await waitForScreen()
            guard !Task.isCancelled, current == session, inCall else { return }
            guard activeScreen else { return pauseCall() }
            keepAwake(true)
            begin(from: nil)
            let active = session
            do { try await listen() } catch {
                guard active == session, inCall else { return }
                return pauseCall("Mikrofonen gick inte att starta.")
            }
            guard active == session, inCall else { return }
            // Långa svar behöver lugn och ro att läsas innan tystnaden pausar samtalet.
            let patience: TimeInterval = callHistory.isEmpty ? 45 : 120
            let start = ProcessInfo.processInfo.systemUptime
            var silence = TurnSilence()
            while active == session, state == .listening, !finishing {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard active == session, !finishing else { return }
                guard UIApplication.shared.applicationState == .active, showingCall else { return pauseCall() }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if silence.ready(text, level: level.value, at: elapsed) || (elapsed > 50 && !words.isEmpty) {
                    finish()
                    return
                }
                if elapsed > patience, words.isEmpty { return pauseCall("Pausat efter en stunds tystnad.") }
            }
        }
    }

    /// För UI-testet på en simulator. Tar aldrig mikrofonen eller kontaktar servern.
    private func sampleCall(_ current: Int) async {
        let turns = [
            ("Är det här ett röstsamtal?", "Öppnar kalendern", "Ja, men jag svarar med text här på skärmen."),
            ("Sparas det vi säger?", nil, "Ja, allt hamnar i chatten."),
        ]
        var round = 0
        while !Task.isCancelled, inCall, current == session {
            let (question, tool, reply) = turns[round % turns.count]
            round += 1
            state = .listening
            words = []
            for word in question.split(separator: " ") {
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                guard inCall, current == session else { return }
                words.append(String(word))
                level.set(words.count.isMultiple(of: 2) ? 0.4 : 0.8)
            }
            level.set(0)
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard inCall, current == session else { return }
            state = .thinking
            words = []
            liveQuestion = question
            liveAnswer = ""
            callDoing = tool
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            guard inCall, current == session else { return }
            callDoing = nil
            liveAnswer = reply
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard inCall, current == session else { return }
            callHistory.append(CallTurn(id: callHistory.count, question: question, answer: reply))
            liveQuestion = nil
            liveAnswer = ""
            answer = reply.split(separator: " ").map(String.init)
            state = .listening
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    func pauseCall(_ message: String? = nil) {
        guard inCall else { return }
        endTurn(releaseAudio: true)
        keepAwake(false)
        callDoing = nil
        liveQuestion = nil
        liveAnswer = ""
        callNote = message
        state = .paused
    }

    func hangUp(openChat: Bool = false) {
        guard inCall else { return }
        let shouldOpen = openChat || (startedWithoutChat && !log.isEmpty)
        let existingChat = savedChatId ?? callChat
        save(final: true, openAfter: shouldOpen && existingChat == nil)
        endTurn(releaseAudio: true)
        keepAwake(false)
        showingCall = false
        words = []
        answer = []
        earlier = []
        log = []
        saved = 0
        callHistory = []
        liveQuestion = nil
        liveAnswer = ""
        callDoing = nil
        savedChatId = nil
        startedWithoutChat = false
        transcript = Transcript()
        retryQuestion = nil
        callNote = nil
        state = .off
        inCall = false
        if shouldOpen, let existingChat {
            onCallSavedChat?(existingChat, true)
        }
    }

    private func endTurn(releaseAudio: Bool = false) {
        session += 1
        turn?.cancel()
        turn = nil
        stop(keepingAudio: !releaseAudio)
    }

    func retryCall() {
        if let retryQuestion, state == .paused, inCall, canListen {
            keepAwake(true)
            ask(retryQuestion)
        }
    }

    private func ask(_ question: String) {
        guard inCall, let server = Keychain.load() else { return hangUp() }
        endTurn()
        let current = session
        words = []
        answer = []
        liveQuestion = question
        liveAnswer = ""
        callDoing = nil
        state = .thinking
        callNote = nil
        retryQuestion = question
        turn = Task {
            do {
                // Orden strömmas rakt in i samtalets skrollvy. Det färdiga svaret flyttas sedan in i historiken.
                let reply = try await server.callWriting(question, history: earlier) { [weak self] doing in
                    guard let self, current == self.session, self.inCall, self.state == .thinking, self.liveAnswer.isEmpty else { return }
                    self.callDoing = doing
                } partial: { [weak self] words in
                    guard let self, current == self.session, self.inCall, self.state == .thinking else { return }
                    self.callDoing = nil
                    self.liveAnswer = words
                    self.answer = words.split(whereSeparator: \.isWhitespace).map(String.init)
                }
                guard current == session, inCall, !Task.isCancelled else { return }
                retryQuestion = nil
                let pair = CallPair(question: question, answer: reply.text)
                earlier.append(pair)
                earlier = Array(earlier.suffix(6))
                log.append(pair)
                callHistory.append(CallTurn(id: callHistory.count, question: question, answer: reply.text))
                liveQuestion = nil
                liveAnswer = ""
                callDoing = nil
                answer = reply.text.split(whereSeparator: \.isWhitespace).map(String.init)
                save()
                Haptics.tap()
                guard canListen else { return pauseCall() }
                resumeCall()
            } catch {
                guard current == session, !Task.isCancelled else { return }
                switch error {
                case ServerError.missing: pauseCall("Butlern behöver uppdateras för röstsamtal.")
                case ServerError.login: pauseCall("Anslut till Butlern på nytt.")
                case ServerError.refused(let reason): pauseCall(reason)
                case ServerError.unreachable: pauseCall("Når inte Butlern. Kontrollera anslutningen.")
                case is DecodingError: pauseCall("Butlerns svar gick inte att läsa.")
                default: pauseCall("Något gick fel. Försök igen.")
                }
            }
        }
    }

    /// Lägger samtalet i chatten. Det som redan är sparat hoppar servern över, så ett misslyckat försök tas igen nästa gång.
    private func save(final: Bool = false, openAfter: Bool = false) {
        guard !simulated, !log.isEmpty, log.count <= 40, let server = Keychain.load() else { return }
        guard final || log.count > saved else { return }
        let id = callId, chat = callChat, pairs = log
        Task {
            do {
                let target = try await server.saveCall(id, chat: chat, pairs: pairs, final: final)
                if id == callId, inCall {
                    saved = max(saved, pairs.count)
                    if let target, !target.isEmpty {
                        callChat = target
                        savedChatId = target
                    }
                }
                if let target, !target.isEmpty {
                    onCallSavedChat?(target, openAfter)
                }
            } catch {}
        }
    }

    func start(from source: CGPoint?, project: String? = nil, destination: ChatDraft? = nil) {
        guard state == .off, !starting else { return }
        guard Keychain.load() != nil else { return }
        starting = true
        self.destination = destination
        let current = session
        self.project = project
        problem = nil
        Task {
            defer {
                starting = false
                if state == .off { self.destination = nil }
            }
            let allowed = await Self.allowed()
            guard current == session else { return }
            guard allowed else {
                problem = "Butlern får inte använda mikrofonen. Slå på Mikrofon och Taligenkänning för Butlern i Inställningar."
                return
            }
            guard await waitForScreen(), current == session else { return }
            begin(from: source)
            let active = session
            do { try await listen() } catch {
                guard active == session else { return }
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

    private func listen() async throws {
        guard let recognizer = Self.swedish, recognizer.isAvailable else { throw CancellationError() }
        self.recognizer = recognizer

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        // Finns svenska i telefonen så lämnar ljudet den aldrig.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request

        // Samma ljudenhet från första frågan till paus eller avslut. Bara inspelning, Butlern svarar med text.
        let activate = !usingAudio
        usingAudio = true
        let engine: AVAudioEngine
        do { engine = try await Self.startAudio(request: request, level: level, activate: activate) } catch {
            if activate, request === self.request { usingAudio = false }
            throw error
        }
        // Samtalet kan ha pausats eller avslutats medan ljudet startade.
        guard request === self.request else {
            Self.audioQueue.async { engine.inputNode.removeTap(onBus: 0); engine.stop() }
            throw CancellationError()
        }
        self.engine = engine

        let session = self.session
        recognition = recognizer.recognitionTask(with: request, resultHandler: Self.results { [weak self] text, firstSound, closes, ended, failed in
            self?.heard(text, firstSound: firstSound, closes: closes, ended: ended, failed: failed, session: session)
        })
    }

    nonisolated private static func startAudio(request: SFSpeechAudioBufferRecognitionRequest, level: Level, activate: Bool) async throws -> AVAudioEngine {
        try await withCheckedThrowingContinuation { done in
            audioQueue.async {
                do {
                    if activate {
                        let audio = AVAudioSession.sharedInstance()
                        try audio.setCategory(.record, mode: .default, options: .duckOthers)
                        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
                        try audio.setActive(true)
                    }
                    let engine = AVAudioEngine()
                    let format = engine.inputNode.outputFormat(forBus: 0)
                    guard format.sampleRate > 0, format.channelCount > 0 else { throw CancellationError() }
                    engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: tap(request, level))
                    engine.prepare()
                    try engine.start()
                    done.resume(returning: engine)
                } catch { done.resume(throwing: error) }
            }
        }
    }

    // De här två körs utanför huvudtråden och får därför inte höra till den.
    nonisolated private static func tap(_ request: SFSpeechAudioBufferRecognitionRequest, _ level: Level) -> AVAudioNodeTapBlock {
        { buffer, _ in
            request.append(buffer)
            level.hear(buffer)
        }
    }

    nonisolated private static func results(_ heard: @escaping @MainActor (String?, TimeInterval?, Bool, Bool, Bool) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let first = result?.bestTranscription.segments.first
            let firstSound = (first?.duration ?? 0) > 0 ? first?.timestamp : nil
            let closes = result?.speechRecognitionMetadata != nil || result?.isFinal == true
            let ended = error != nil || result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in heard(text, firstSound, closes, ended, failed) }
        }
    }

    nonisolated private static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func heard(_ text: String?, firstSound: TimeInterval?, closes: Bool, ended: Bool, failed: Bool, session: Int) {
        guard session == self.session, state == .listening else { return }
        if let text {
            transcript.hear(text, closes: closes, firstSound: firstSound)
            words = transcript.words
            if !words.isEmpty, !answer.isEmpty { answer = [] }
        }
        guard ended else { return }
        heardAll = true
        // Igenkänningen gav upp mitt i. Det som hann höras läggs i skrivfältet, bara Max bestämmer när något skickas.
        guard !finishing else { return }
        if inCall {
            if failed || words.isEmpty { pauseCall("Jag hörde inte allt. Prova igen.") }
            else { finish() }
            return
        }
        if words.isEmpty { fail() } else {
            leave()
            problem = "Jag tappade ljudet. Läs igenom och skicka själv."
        }
    }

    private func fail() {
        destination = nil
        stop()
        state = .off
        problem = "Jag hörde inget. Försök igen."
    }

    /// Max är klar. De sista orden hinner komma in innan meddelandet skickas.
    func finish() {
        guard state == .listening, !finishing else { return }
        finishing = true
        silence()
        let session = self.session
        Task {
            for _ in 0..<14 where !heardAll && request != nil { try? await Task.sleep(for: .milliseconds(50)) }
            guard session == self.session, state == .listening else { return }
            if inCall {
                guard UIApplication.shared.applicationState == .active, !words.isEmpty else { return pauseCall() }
                ask(text)
            } else {
                stop()
                if words.isEmpty { destination = nil }
                state = words.isEmpty ? .off : .sent
            }
        }
    }

    func cancel() {
        if inCall { return hangUp() }
        session += 1
        destination = nil
        guard state == .listening || state == .sent else { return }
        stop()
        state = .off
    }

    /// Appen försvann medan Max pratade.
    func leave() {
        if inCall { return pauseCall() }
        guard state == .listening else { return }
        if !words.isEmpty {
            if let destination { destination.append(text) }
            else { leftover = Dictation(words: text, project: project) }
        }
        cancel()
    }

    /// Flocken har lämnat över till chatten.
    func close() {
        if state == .sent { destination = nil; state = .off }
    }

    private func silence() {
        demo?.cancel()
        level.set(0)
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            Self.audioQueue.async { engine.stop() }
        }
        engine = nil
        request?.endAudio()
    }

    private func stop(keepingAudio: Bool = false) {
        silence()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        request = nil
        if usingAudio, !keepingAudio {
            usingAudio = false
            Self.audioQueue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        }
    }

    /// Påhittad röst till filmen från bygget, simulatorn har ingen mikrofon.
    func playDemo(_ text: String) async {
        guard state == .off else { return }
        project = nil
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
