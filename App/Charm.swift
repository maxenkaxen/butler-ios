import AVFoundation
import CoreBluetooth
import Speech
import SwiftUI
import UIKit

/// Prov: en Bluetooth-charm (eller datorn som låtsas vara en) håller in en knapp och pratar med Butlern
/// medan telefonen ligger låst. Appen tar emot ljudet, gör om det till text i telefonen, frågar Butlern
/// via samma väg som röstsamtalet och säger svaret. Öppnas med `butlern://charm`; är avstängd tills Max slår på den.
@MainActor @Observable
final class Charm: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, AVAudioPlayerDelegate {
    static let shared = Charm()

    static let service = CBUUID(string: "9E7E836C-867C-4EE7-BFCF-EB08CBAC4826")
    /// Charmen → telefonen (notify): start, ljud, slut.
    static let speech = CBUUID(string: "722BEB1A-9E7E-49BA-B2A7-A321F35FC2CA")
    /// Telefonen → charmen (write): "T" + vad den hörde, "S" + Butlerns svar, "F" + vad som gick fel.
    static let reply = CBUUID(string: "35B18649-1A6E-40F6-823C-3F0C66019835")
    nonisolated private static let restoreId = "se.butlern.charm"
    nonisolated private static let enabledKey = "charm.on"
    nonisolated private static let peripheralKey = "charm.enhet"
    nonisolated private static let logKey = "charm.logg"

    private(set) var enabled = UserDefaults.standard.bool(forKey: Charm.enabledKey)
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var retrySearch: Task<Void, Never>?
    @ObservationIgnored private var receiver: CharmReceiver?
    private(set) var watchDigits: String?
    private(set) var incoming = false
    private(set) var status = "Av"
    private(set) var log: [String] = UserDefaults.standard.stringArray(forKey: Charm.logKey) ?? []

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var replyChar: CBCharacteristic?

    // Ett pågående tal
    @ObservationIgnored private var decoder = CharmADPCM()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var started = Date()
    @ObservationIgnored private var released: Date?
    @ObservationIgnored private var bytes = 0
    @ObservationIgnored private var nextSeq: UInt8 = 0
    @ObservationIgnored private var lost = 0
    @ObservationIgnored private var audioTimeout: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?
    @ObservationIgnored private var background: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var keepAlive: AVAudioPlayer?
    @ObservationIgnored private var partial = ""
    @ObservationIgnored private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    // MARK: Start och stopp

    /// Körs när appen startar, även när iOS väcker den i bakgrunden för charmens skull.
    func resumeIfEnabled(_ launch: [UIApplication.LaunchOptionsKey: Any]?) {
        let restored = launch?[.bluetoothCentrals] != nil
        if restored { note("iOS startade appen för charmen") }
        if enabled || restored { start() }
    }

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        UserDefaults.standard.set(on, forKey: Charm.enabledKey)
        if on {
            Task { await Self.askPermissions() }
            start()
        } else {
            stopSearch()
            central?.delegate = nil
            central = nil
            status = "Av"
        }
    }

    private func stopSearch() {
        retrySearch?.cancel()
        watchDigits = nil
        receiver?.close()
        receiver = nil
        incoming = false
        central?.stopScan()
        if let peripheral {
            peripheral.delegate = nil
            central?.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
        replyChar = nil
        cancelSpeech()
    }

    func searchAgain() {
        guard enabled else { return }
        stopSearch()
        UserDefaults.standard.removeObject(forKey: Charm.peripheralKey)
        note("Ny sökning efter en aktiv charm")
        status = "Letar efter charmen"
        if let central, central.state == .poweredOn {
            central.scanForPeripherals(withServices: [Charm.service])
        } else { start() }
    }

    func listenForWatch() {
        guard enabled else { return }
        stopSearch()
        incoming = true
        status = "Öppnar för klockan"
        let receiver = CharmReceiver()
        self.receiver = receiver
        receiver.open(self)
    }

    func confirmWatch() { receiver?.accept() }

    func watchState(_ message: String, digits: String? = nil) {
        guard incoming else { return }
        watchDigits = digits
        status = message
        note(message)
    }

    func cancelSpeech() {
        turn += 1
        guard task != nil || player != nil || keepAlive != nil || background != .invalid else { return }
        stopRecognition()
        player?.stop()
        player = nil
        release()
    }

    nonisolated private static func askPermissions() async {
        _ = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0) }
        }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    private func start() {
        guard central == nil else { return }
        status = "Startar Bluetooth"
        central = CBCentralManager(delegate: self, queue: nil, options: [
            CBCentralManagerOptionRestoreIdentifierKey: Charm.restoreId,
            CBCentralManagerOptionShowPowerAlertKey: false,
        ])
    }

    func clearLog() {
        log = []
        UserDefaults.standard.removeObject(forKey: Charm.logKey)
    }

    // MARK: Bluetooth (alla svar kommer på huvudtråden, eftersom kön är nil)

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let found = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        MainActor.assumeIsolated {
            guard central === self.central, enabled, !incoming, let found else { return }
            peripheral = found
            found.delegate = self
            note("Återställd koppling (\(found.state == .connected ? "ansluten" : "väntar"))")
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            guard central === self.central, enabled, !incoming else { return }
            switch state {
            case .poweredOn: find()
            case .unauthorized: status = "Butlern saknar lov för Bluetooth (Inställningar → Butlern)"
            case .poweredOff: status = "Bluetooth är avstängt"
            default: status = "Bluetooth är inte redo"
            }
        }
    }

    private func find() {
        guard let central else { return }
        if let peripheral {
            if peripheral.state == .connected { discover(peripheral) } else { connect(peripheral) }
            return
        }
        if let raw = UserDefaults.standard.string(forKey: Charm.peripheralKey), let id = UUID(uuidString: raw),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
        } else if let linked = central.retrieveConnectedPeripherals(withServices: [Charm.service]).first {
            connect(linked)
        }
        // Letar också, ifall datorn har bytt Bluetooth-adress sedan sist.
        central.scanForPeripherals(withServices: [Charm.service])
        if peripheral == nil { status = "Letar efter charmen" }
    }

    /// Utan tidsgräns: iOS ansluter själv när charmen dyker upp, även med appen i bakgrunden.
    private func connect(_ found: CBPeripheral) {
        if let old = peripheral, old.identifier != found.identifier {
            old.delegate = nil
            central?.cancelPeripheralConnection(old)
            replyChar = nil
            cancelSpeech()
        }
        retrySearch?.cancel()
        peripheral = found
        found.delegate = self
        status = "Väntar på charmen"
        if found.state == .connected { discover(found) }
        else { central?.connect(found) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover found: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        MainActor.assumeIsolated {
            guard central === self.central, enabled, !incoming else { return }
            central.stopScan()
            if peripheral === found, found.state == .connecting { return }
            note("Hittade en charm i närheten")
            connect(found)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect connected: CBPeripheral) {
        MainActor.assumeIsolated {
            guard central === self.central, connected === peripheral, !incoming else { return }
            central.stopScan()
            note("Bluetooth anslutet")
            discover(connected)
        }
    }

    private func discover(_ connected: CBPeripheral) {
        retrySearch?.cancel()
        attempts = 0
        replyChar = nil
        connected.delegate = self
        status = "Söker ljudfunktionen"
        connected.discoverServices([Charm.service])
    }

    private func again(_ device: CBPeripheral, _ reason: String) {
        note(reason)
        retrySearch?.cancel()
        guard attempts < 3 else {
            status = reason + " Prova att ansluta från klockan."
            return
        }
        attempts += 1
        status = "Söker igen (\(attempts)/3)"
        let delay = attempts
        retrySearch = Task { [weak self, weak device] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, let device, device === self.peripheral, device.state == .connected else { return }
            // Läs hela listan även när iOS bara hittat klockans inbyggda tjänster.
            device.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect failed: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard central === self.central, failed === peripheral else { return }
            note("Kunde inte ansluta. " + (error?.localizedDescription ?? "Okänt fel"))
            retry(failed)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral gone: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard central === self.central, gone === peripheral, gone.state == .disconnected else { return }
            note("Charmen kopplade ner")
            replyChar = nil
            cancelSpeech()
            retry(gone)
        }
    }

    private func retry(_ device: CBPeripheral) {
        guard enabled, !incoming, let central, central.state == .poweredOn else { return }
        connect(device)
        central.scanForPeripherals(withServices: [Charm.service])
    }

    nonisolated func peripheral(_ device: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, device.state == .connected else { return }
            if replyChar == nil || invalidatedServices.contains(where: { $0.uuid == Charm.service }) {
                discover(device)
            }
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral else { return }
            if let error { return again(device, error.localizedDescription) }
            guard let found = device.services?.first(where: { $0.uuid == Charm.service }) else {
                return again(device, "Ljudfunktionen saknas bland \(device.services?.count ?? 0) tjänster.")
            }
            device.discoverCharacteristics([Charm.speech, Charm.reply], for: found)
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor found: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, found.uuid == Charm.service else { return }
            if let error { return again(device, error.localizedDescription) }
            let all = found.characteristics ?? []
            guard let speech = all.first(where: { $0.uuid == Charm.speech && $0.properties.contains(.notify) }),
                  let reply = all.first(where: { $0.uuid == Charm.reply && $0.properties.contains(.write) }) else {
                return again(device, "Saknar ljud eller svar.")
            }
            replyChar = reply
            status = "Ansluter ljudet"
            if speech.isNotifying { ready(device) }
            else { device.setNotifyValue(true, for: speech) }
        }
    }

    private func ready(_ device: CBPeripheral) {
        retrySearch?.cancel()
        UserDefaults.standard.set(device.identifier.uuidString, forKey: Charm.peripheralKey)
        status = "Redo. Håll in på klockan och prata."
        note("Ljudet är anslutet")
    }

    nonisolated func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, characteristic.uuid == Charm.speech else { return }
            if let error { return again(device, error.localizedDescription) }
            guard characteristic.isNotifying else { return again(device, "Ljudet kopplades från.") }
            ready(device)
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didUpdateValueFor char: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, char.uuid == Charm.speech, error == nil, let data = char.value else { return }
            receive(data)
        }
    }

    func receive(_ data: Data) {
        guard enabled else { return }
        switch CharmPacket(data) {
        case .start: begin()
        case .audio(let seq, let adpcm): hear(seq: seq, adpcm: adpcm)
        case .end: end()
        case .unknown: break
        }
    }

    private func send(_ kind: Character, _ text: String) {
        if let receiver { return receiver.send(kind, text) }
        guard let peripheral, let replyChar, peripheral.state == .connected else { return }
        let room = peripheral.maximumWriteValueLength(for: .withResponse)
        var data = Data(String(kind).utf8) + Data(text.utf8)
        if data.count > room {
            data = Data(data.prefix(room))
            while !data.isEmpty && String(data: data, encoding: .utf8) == nil { data.removeLast() }
        }
        peripheral.writeValue(data, for: replyChar, type: .withResponse)
    }

    nonisolated func peripheral(_ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, let error else { return }
            note("Svaret nådde inte klockan. " + error.localizedDescription)
        }
    }

    // MARK: Ett tal

    private func begin() {
        finishing?.cancel()
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        turn += 1
        hold()
        stayAwake()
        decoder.reset()
        started = Date()
        released = nil
        bytes = 0
        nextSeq = 0
        lost = 0
        partial = ""
        let place = UIApplication.shared.applicationState == .active ? "förgrunden" : "bakgrunden"
        note("Knappen in (appen i \(place))")
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "sv-SE")), recognizer.isAvailable else {
            request = nil
            return fail("Taligenkänningen är inte tillgänglig")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // Delresultaten gör att svaret kan gå iväg direkt när knappen släpps, i stället för att vänta på "slutgiltigt".
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = ["Butlern", "Butler"]
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        audioTimeout?.cancel()
        let current = turn
        audioTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(48)) } catch { return }
            guard let self, self.turn == current, self.released == nil, self.request != nil else { return }
            self.stopRecognition()
            self.fail("Ljudet avbröts. Prova igen.")
        }
        task = recognizer.recognitionTask(with: request, resultHandler: Self.results(turn: turn))
    }

    /// Skapas utanför huvudtråden, eftersom taligenkänningen svarar på en egen tråd.
    nonisolated private static func results(turn: Int) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let final = result?.isFinal == true
            let text = result?.bestTranscription.formattedString
            let problem = error?.localizedDescription
            Task { @MainActor in Charm.shared.recognized(turn: turn, final: final, text: text, error: problem) }
        }
    }

    private func hear(seq: UInt8, adpcm: Data) {
        guard let request else { return }
        if seq != nextSeq { lost += Int(seq &- nextSeq) }
        nextSeq = seq &+ 1
        bytes += adpcm.count
        let samples = decoder.decode(adpcm)
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let out = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, s) in samples.enumerated() { out[i] = Float(s) / 32768 }
        request.append(buffer)
    }

    private func end() {
        guard request != nil, released == nil else { return }
        audioTimeout?.cancel()
        let now = Date()
        released = now
        let seconds = Double(bytes * 2) / 16_000
        let lostText = lost > 0 ? ", \(lost) paket tappade" : ""
        note(String(format: "Knappen ute: %.1f s ljud på %.1f s", seconds, now.timeIntervalSince(started)) + lostText)
        request?.endAudio()
        let current = turn
        finishing = Task { [weak self] in
            // Kommer inget slutgiltigt resultat strax efter att knappen släppts duger det senaste delresultatet.
            try? await Task.sleep(for: .seconds(1.2))
            guard let self, !Task.isCancelled, self.turn == current, self.task != nil else { return }
            if !self.partial.isEmpty { return self.finish(self.partial) }
            try? await Task.sleep(for: .seconds(6.8))
            guard !Task.isCancelled, self.turn == current, self.task != nil else { return }
            if !self.partial.isEmpty { return self.finish(self.partial) }
            self.stopRecognition()
            self.fail("Taligenkänningen hörde inget på 8 s")
        }
    }

    private func recognized(turn: Int, final: Bool, text: String?, error: String?) {
        guard turn == self.turn, task != nil else { return }
        if let text, !text.isEmpty { partial = text }
        if final {
            finish(partial)
        } else if let error {
            if released != nil, !partial.isEmpty { return finish(partial) }
            stopRecognition()
            fail("Taligenkänningen: " + error)
        }
    }

    private func stopRecognition() {
        audioTimeout?.cancel()
        finishing?.cancel()
        let running = task
        task = nil
        request = nil
        running?.cancel()
    }

    private func finish(_ text: String) {
        stopRecognition()
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return fail("Hörde inga ord") }
        let wait = released.map { Date().timeIntervalSince($0) } ?? 0
        note(String(format: "Talet uppfattat efter %.1f s", wait))
        send("T", words)
        let current = turn
        Task { await ask(words, turn: current) }
    }

    private func ask(_ text: String, turn current: Int) async {
        guard let server = Keychain.load() else {
            return fail("Hittar inte servern (appen är inte parad, eller telefonen har inte låsts upp sedan omstart)")
        }
        let asked = Date()
        do {
            let voice = CallVoice(rawValue: UserDefaults.standard.string(forKey: "samtalRost") ?? "")?.serverName ?? "mattias"
            let reply = try await server.call(text, history: [], localVoice: false, voice: voice)
            guard current == turn else { return note("Kastade ett svar på en äldre fråga") }
            let total = released.map { Date().timeIntervalSince($0) } ?? 0
            note(String(format: "Svar efter %.1f s, totalt %.1f s", Date().timeIntervalSince(asked), total))
            send("S", reply.text)
            await LocalAlerts.notify(title: "Charm", body: "Du: \(text)\nButlern: \(reply.text)", link: nil)
            play(reply)
        } catch {
            guard current == turn else { return }
            fail(String(format: "Servern efter %.1f s: ", Date().timeIntervalSince(asked)) + error.localizedDescription)
        }
    }

    /// Tyst ljud medan telefonen tolkar och väntar på Butlern. Utan det fryser iOS appen efter ungefär 30 s i bakgrunden.
    private func stayAwake() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try session.setActive(true)
            if keepAlive == nil {
                let quiet = try AVAudioPlayer(data: Self.silence)
                quiet.numberOfLoops = -1
                keepAlive = quiet
            }
            if keepAlive?.play() != true { note("Kunde inte hålla appen vaken") }
        } catch {
            note("Kunde inte hålla appen vaken: " + error.localizedDescription)
        }
    }

    /// En halv sekund tystnad som WAV (8 kHz, 16 bit, mono).
    nonisolated private static let silence: Data = {
        let samples = 4_000, size = samples * 2
        func le32(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24 & 0xFF)] }
        var d = Data("RIFF".utf8) + le32(36 + size) + Data("WAVEfmt ".utf8)
        d += le32(16) + [1, 0, 1, 0] + le32(8_000) + le32(16_000) + [2, 0, 16, 0]
        d += Data("data".utf8) + le32(size) + Data(count: size)
        return d
    }()

    private func play(_ reply: CallReply) {
        keepAlive?.stop()
        keepAlive = nil
        guard let data = reply.audio else {
            note("Inget ljud i svaret")
            return release()
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            let sound = try AVAudioPlayer(data: data)
            sound.delegate = self
            player = sound
            if !sound.play() {
                player = nil
                note("Kunde inte spela svaret")
                release()
            }
        } catch {
            player = nil
            note("Ljudet: " + error.localizedDescription)
            release()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ sound: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === sound else { return }
            self.player = nil
            self.note("Svaret uppläst")
            self.release()
        }
    }

    private func fail(_ message: String) {
        note("Fel: " + message)
        send("F", message)
        Task { await LocalAlerts.notify(title: "Charm", body: message, link: nil) }
        release()
    }

    // MARK: Bakgrundstid och logg

    /// Ber iOS om lite extra tid så att svaret hinner komma fram även om telefonen är låst.
    private func hold() {
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "charm", expirationHandler: Self.expired)
    }

    nonisolated private static func expired() {
        Task { @MainActor in
            Charm.shared.note("iOS tog slut på bakgrundstid")
            Charm.shared.endHold()
        }
    }

    /// Turen är slut: tystnaden stängs av och iOS får tillbaka sin bakgrundstid.
    private func release() {
        if player == nil {
            if let quiet = keepAlive {
                quiet.stop()
                keepAlive = nil
            }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        endHold()
    }

    private func endHold() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func note(_ line: String) {
        let stamp = Date().formatted(.dateTime.hour().minute().second())
        log.insert("\(stamp)  \(line)", at: 0)
        if log.count > 80 { log.removeLast(log.count - 80) }
        UserDefaults.standard.set(log, forKey: Charm.logKey)
    }
}

/// Klockan och charmen nås även via `butlern://charm`.
struct CharmView: View {
    @Environment(\.dismiss) private var dismiss
    private var charm: Charm { Charm.shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Lyssna efter charmen", isOn: Binding(get: { charm.enabled }, set: { charm.setEnabled($0) }))
                    Text(charm.status).foregroundStyle(.secondary)
                    if charm.enabled {
                        if let digits = charm.watchDigits {
                            Text(digits)
                                .font(.largeTitle.monospacedDigit().weight(.medium))
                                .frame(maxWidth: .infinity)
                            Button("Siffrorna stämmer") { charm.confirmWatch() }
                        }
                        Button("Sök på nytt", systemImage: "arrow.clockwise") { charm.searchAgain() }
                        if !charm.incoming {
                            Button("Anslut från klockan", systemImage: "applewatch.radiowaves.left.and.right") {
                                charm.listenForWatch()
                            }
                        }
                    }
                } footer: {
                    Text("Öppna Butlern på klockan. Håll in skärmen eller övre knappen och släpp när du pratat klart. Svaret visas på klockan och läses upp i telefonen eller hörlurarna.")
                }
                Section("Logg") {
                    if charm.log.isEmpty { Text("Inget ännu").foregroundStyle(.secondary) }
                    ForEach(Array(charm.log.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Charm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Rensa") { charm.clearLog() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Klar") { dismiss() } }
            }
        }
    }
}
