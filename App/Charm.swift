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
    nonisolated private static let approvalKey = "charm.godkandKlocka"
    @ObservationIgnored private var conversation = CharmConversation()
    @ObservationIgnored private var challenge: (id: String, digits: String, expires: Date)?
    @ObservationIgnored private var proposal: WatchProposal?
    @ObservationIgnored private var lastCard: Int?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private var noticesTask: Task<Void, Never>?
    @ObservationIgnored private var lastWake = Date.distantPast
    /// Bottarna som klockan senast fick, och när listan hämtades.
    @ObservationIgnored private var watchBots: WatchBotList? = {
        guard let data = UserDefaults.standard.data(forKey: Charm.botsKey) else { return nil }
        return try? JSONDecoder().decode(WatchBotList.self, from: data)
    }() {
        didSet { UserDefaults.standard.set(watchBots.flatMap { try? JSONEncoder().encode($0) }, forKey: Charm.botsKey) }
    }
    nonisolated private static let botsKey = "charm.bottar"
    /// Max valde en bot på klockan men mobilen kände inte igen listan.
    @ObservationIgnored private var unknownBot = false
    /// Sant när klockan har fått listan över den här kopplingen.
    @ObservationIgnored private var botsDelivered = false
    /// Väntan på en bots svar, så att den kan avbrytas när Max avbryter på klockan.
    @ObservationIgnored private var botFetch: Task<(Data, URLResponse), Error>?
    @ObservationIgnored private var botsFetched = Date.distantPast
    @ObservationIgnored private var botsTask: Task<Void, Never>?
    /// Boten som Max pratar med just nu, eller nil för Butlern.
    @ObservationIgnored private var chosenBot: (id: String, name: String)?
    /// Notiser som ska till klockan men inte har kommit fram. Skickas nästa gång kopplingen är uppe.
    @ObservationIgnored private var watchOutbox: [OutgoingNotice] = []
    nonisolated private static let noticeKey = "charm.notiser"
    /// Turen som väntar på ett svar åt klockan, så att en äldre fråga inte nollställer en nyare.
    @ObservationIgnored private var askingTurn: Int?
    @ObservationIgnored private var pendingVitals: (turn: Int, question: String, request: WatchVitalsRequest)?
    @ObservationIgnored private var vitalsTimeout: Task<Void, Never>?
    private(set) var trustedWatch = UserDefaults.standard.string(forKey: Charm.approvalKey)
    private(set) var awaitingCode = false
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
        noticesTask?.cancel()
        noticesTask = nil
        botsTask?.cancel()
        botsTask = nil
        botsDelivered = false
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
        guard receiver != nil else { return }
        watchDigits = digits
        status = message
        note(message)
    }

    func cancelSpeech() {
        clearWatchSession()
        turn += 1
        stopBotFetch()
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
            closeBridge()
            noticesTask?.cancel()
            noticesTask = nil
            botsTask?.cancel()
            botsTask = nil
            botsDelivered = false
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
        noticesTask?.cancel()
        noticesTask = nil
        botsTask?.cancel()
        botsTask = nil
        botsDelivered = false
        attempts = 0
        replyChar = nil
        connected.delegate = self
        status = "Söker ljudfunktionen"
        connected.discoverServices([Charm.service])
    }

    private func again(_ device: CBPeripheral, _ reason: String) {
        if attempts < 3 || attempts % 10 == 0 { note(reason) }
        retrySearch?.cancel()
        attempts += 1
        // Klockan kan vara ansluten innan Butlern på klockan har startat sin ljudtjänst.
        // Vänta då i stället för att ge upp: först snabbt, sedan var 20:e sekund.
        status = attempts <= 3 ? "Söker igen (\(attempts)/3)" : "Väntar på Butlern på klockan. Öppna den en gång."
        let delay = attempts <= 3 ? attempts : 20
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
            closeBridge()
            noticesTask?.cancel()
            noticesTask = nil
            botsTask?.cancel()
            botsTask = nil
            botsDelivered = false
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
            guard device === self.peripheral, device.state == .connected, receiver == nil else { return }
            if replyChar == nil || invalidatedServices.contains(where: { $0.uuid == Charm.service }) {
                discover(device)
            }
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, device.state == .connected else { return }
            if let error {
                note("Tjänster: " + Charm.describe(error))
                return bridge(device)
            }
            guard let found = device.services?.first(where: { $0.uuid == Charm.service }) else {
                return bridge(device)
            }
            device.discoverCharacteristics([Charm.speech, Charm.reply], for: found)
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor found: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, found.uuid == Charm.service else { return }
            if let error { return again(device, "Egenskaper: " + Charm.describe(error)) }
            let all = found.characteristics ?? []
            note("Egenskaper: " + all.map { "\($0.uuid.uuidString.prefix(8)) \($0.properties.rawValue)" }.joined(separator: ", "))
            guard let speech = all.first(where: { $0.uuid == Charm.speech && $0.properties.contains(.notify) }),
                  let reply = all.first(where: { $0.uuid == Charm.reply && $0.properties.contains(.write) }) else {
                return again(device, "Saknar ljud eller svar.")
            }
            replyChar = reply
            status = "Ansluter ljudet"
            note("Slår på ljudet (lyssnar redan: \(speech.isNotifying))")
            if speech.isNotifying { ready(device) }
            else { device.setNotifyValue(true, for: speech) }
        }
    }

    /// iPhone ser inte klockans tjänst (klockan är känd som ett annat tillbehör), men länken står.
    /// Då öppnar mobilen Butlerns tjänst, och klockan använder den över samma länk.
    private func bridge(_ device: CBPeripheral) {
        retrySearch?.cancel()
        UserDefaults.standard.set(device.identifier.uuidString, forKey: Charm.peripheralKey)
        guard receiver == nil else { return }
        note("Ansluten. Klockan använder mobilens tjänst.")
        status = "Ansluten. Väntar på Butlern på klockan."
        let receiver = CharmReceiver()
        self.receiver = receiver
        receiver.open(self, bridged: true)
    }

    /// Länken är borta eller klockans egen tjänst fungerar: då behövs inte mobilens tjänst.
    private func closeBridge() {
        guard !incoming, let receiver else { return }
        receiver.close()
        self.receiver = nil
        watchDigits = nil
    }

    /// Klockan och mobilen har godkänt varandra över mobilens tjänst.
    func watchReady() {
        fetchWatchNotices()
        refreshWatchBots(force: true)
    }

    /// Sant när ett meddelande kan nå klockan, oavsett väg.
    private var linkReady: Bool {
        if let receiver { return receiver.approvedWatch != nil }
        guard let peripheral, replyChar != nil else { return false }
        return peripheral.state == .connected
    }

    private func ready(_ device: CBPeripheral) {
        retrySearch?.cancel()
        closeBridge()
        UserDefaults.standard.set(device.identifier.uuidString, forKey: Charm.peripheralKey)
        status = "Redo. Håll in på klockan och prata."
        note("Ljudet är anslutet")
        fetchWatchNotices()
        refreshWatchBots(force: true)
    }

    /// Max håller in knappen, väntar på ett svar eller lyssnar på det.
    private var talking: Bool {
        request != nil || askingTurn != nil || pendingVitals != nil || player?.isPlaying == true
    }

    /// Klockan väcker mobilen med jämna mellanrum. Då hämtas det som är nytt, högst var 30:e sekund.
    private func wake() {
        guard Date().timeIntervalSince(lastWake) >= 30 else { return }
        note("Klockan väckte mobilen")
        fetchWatchNotices()
        refreshWatchBots(force: false)
    }

    /// Skickar bottarnas namn till klockan. När kopplingen nyss kom upp alltid, annars högst var tionde minut.
    private func refreshWatchBots(force: Bool) {
        if force { botsTask?.cancel(); botsTask = nil }
        guard botsTask == nil, force || !botsDelivered || Date().timeIntervalSince(botsFetched) >= 600 else { return }
        botsTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.botsTask = nil } }
            let errand = Errand()
            defer { errand.end() }
            guard let server = Keychain.load(), let bots = try? await server.bots(), !Task.isCancelled else { return }
            let list = WatchBotList(bots.filter { !$0.isMainButler }.map { ($0.id, $0.name) }, main: Server.main)
            // Vänta tills Max är klar med det han gör på klockan, högst en minut.
            var waited = 0
            while self.talking, waited < 60 {
                if (try? await Task.sleep(for: .seconds(1))) == nil { return }
                waited += 1
            }
            guard !Task.isCancelled, self.linkReady, !self.talking else { return }
            self.botsFetched = Date()
            if !force && self.botsDelivered && list == self.watchBots { return }
            self.watchBots = list
            self.send("L", list.message)
            self.botsDelivered = true
        }
    }

    /// Notiserna sparas en stund, så att en notis som Max trycker på i klockan kan öppnas i mobilen.
    private func remember(_ notices: [PhoneNotice]) {
        var saved = UserDefaults.standard.dictionary(forKey: Self.noticeKey) as? [String: [String]] ?? [:]
        for notice in notices { saved[String(notice.id)] = [notice.title, notice.body, notice.link] }
        let keep = saved.keys.compactMap(Int.init).sorted().suffix(30).map(String.init)
        saved = saved.filter { keep.contains($0.key) }
        UserDefaults.standard.set(saved, forKey: Self.noticeKey)
    }

    private func openNotice(_ id: Int) {
        let saved = (UserDefaults.standard.dictionary(forKey: Self.noticeKey) as? [String: [String]])?[String(id)]
        let link = saved.flatMap { $0.count == 3 ? $0[2] : nil } ?? "butlern://open"
        note("Klockan öppnar en notis i mobilen")
        if UIApplication.shared.applicationState == .active {
            if let url = URL(string: link) { LocalAlerts.open(url) }
            return
        }
        // En app kan inte öppna sig själv. Mobilen plingar i stället, och ett tryck öppnar rätt ställe.
        let title = saved?.first ?? "Butlern"
        let body = saved.flatMap { $0.count == 3 ? $0[1] : nil } ?? "Tryck för att öppna Butlern."
        Task { await LocalAlerts.notify(title: title, body: body, link: link, id: "butlern-oppna-\(id)") }
    }

    /// Klockan delar texten vid `|`, så titeln får inte innehålla något.
    private static func watchText(id: Int, title: String, body: String) -> String {
        let flat = { (text: String) in text.replacingOccurrences(of: "\n", with: " ") }
        let head = String(flat(title).replacingOccurrences(of: "|", with: "/").prefix(60))
        return "\(id)|\(head)|\(flat(body))"
    }

    private struct OutgoingNotice {
        let text: String
        let watchID: Int?
        let added: Date
    }

    private func fetchWatchNotices() {
        lastWake = Date()
        // En hämtning som redan pågår får göra klart, annars kan notiser kvitteras utan att nå klockan.
        guard noticesTask == nil else { return }
        noticesTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled { self.noticesTask = nil }
            }
            guard let server = Keychain.load() else { return }
            // Avslutas i tid även om iOS tar slut på bakgrundstid, så att appen inte stängs.
            let errand = Errand()
            defer { errand.end() }
            do {
                // Notiser åt mobilen. En äldre server saknar dem, och då hoppas de över.
                let phone = (try? await server.phoneNotices()) ?? []
                if !phone.isEmpty {
                    for notice in phone {
                        let key = notice.tag.isEmpty ? String(notice.id) : notice.tag
                        await LocalAlerts.notify(title: notice.title, body: notice.body, link: notice.link, id: "butlern-notis-\(key)")
                    }
                    self.remember(phone)
                    try await server.finishPhoneNotices(phone.map(\.id))
                    // Kvitterade hos servern: från och med nu finns de bara här, tills klockan har fått dem.
                    let now = Date()
                    self.watchOutbox.append(contentsOf: phone.map {
                        OutgoingNotice(text: Self.watchText(id: $0.id, title: $0.title, body: $0.body), watchID: nil, added: now)
                    })
                    if self.watchOutbox.count > 10 { self.watchOutbox.removeFirst(self.watchOutbox.count - 10) }
                    self.note("\(phone.count) \(phone.count == 1 ? "notis" : "notiser") från servern")
                }
                guard !Task.isCancelled else { return }
                // Klockans egen kö ligger kvar på servern tills den kvitteras, så den sparas inte här.
                // Ett fel i den får inte stoppa notiserna som redan hämtats.
                let notices = (try? await server.watchNotices()) ?? []
                guard !Task.isCancelled else { return }
                let now = Date()
                self.watchOutbox.removeAll { now.timeIntervalSince($0.added) > 12 * 3600 }
                let queued = self.watchOutbox.count
                let outgoing = Array(self.watchOutbox) + notices.map {
                    OutgoingNotice(text: Self.watchText(id: 0, title: "Butlern", body: $0.text), watchID: $0.id, added: Date())
                }
                guard !outgoing.isEmpty else { return }
                var sent: [Int] = []
                var delivered = 0
                var busy = false
                for (index, notice) in outgoing.enumerated() {
                    if index > 0 && (try? await Task.sleep(for: .seconds(1.5))) == nil { break }
                    // Vänta medan Max pratar med klockan eller väntar på ett svar, högst en minut.
                    var waited = 0
                    while self.talking, waited < 60, !Task.isCancelled {
                        if (try? await Task.sleep(for: .seconds(1))) == nil { break }
                        waited += 1
                    }
                    busy = self.talking && !Task.isCancelled
                    guard !busy, !Task.isCancelled, self.linkReady else { break }
                    self.send("N", notice.text)
                    delivered += 1
                    if index < queued { self.watchOutbox.removeFirst() }
                    if let id = notice.watchID { sent.append(id) }
                }
                if delivered > 0 {
                    self.note("Skickade \(delivered) \(delivered == 1 ? "notis" : "notiser") till klockan")
                }
                let left = outgoing.count - delivered
                if left > 0 && !Task.isCancelled {
                    self.note(busy ? "Klockan var upptagen. \(left) väntar till nästa gång."
                                   : "Klockan nåddes inte. \(left) väntar till nästa gång.")
                }
                // Kvitteras även om hämtningen avbröts, annars skickas samma notis igen nästa gång.
                if !sent.isEmpty {
                    let ids = sent
                    await Task { try? await server.finishWatchNotices(ids) }.value
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.note("Besked till klockan: " + error.localizedDescription)
            }
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, characteristic.uuid == Charm.speech else { return }
            if let error {
                // Visa vad klockan har under ljudet, så att det syns i loggen varför det inte gick att slå på.
                device.discoverDescriptors(for: characteristic)
                return again(device, "Slå på ljudet: " + Charm.describe(error))
            }
            guard characteristic.isNotifying else { return again(device, "Ljudet kopplades från.") }
            ready(device)
        }
    }

    nonisolated func peripheral(_ device: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral else { return }
            if let error { return note("Beskrivningar: " + Charm.describe(error)) }
            note("Beskrivningar: " + (characteristic.descriptors ?? []).map { $0.uuid.uuidString }.joined(separator: ", "))
        }
    }

    /// Felet med domän och kod, så att loggen säger exakt vad Bluetooth svarade.
    nonisolated static func describe(_ error: Error) -> String {
        let ns = error as NSError
        let domain = ns.domain.replacingOccurrences(of: "CBATTErrorDomain", with: "ATT").replacingOccurrences(of: "CBErrorDomain", with: "CB")
        return "\(ns.localizedDescription) (\(domain) \(ns.code))"
    }

    nonisolated func peripheral(_ device: CBPeripheral, didUpdateValueFor char: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard device === self.peripheral, char.uuid == Charm.speech, error == nil, let data = char.value else { return }
            receive(data)
        }
    }

    func receive(_ data: Data) {
        guard enabled else { return }
        if let action = WatchCommand(data) { return command(action) }
        switch CharmPacket(data) {
        case .start(let bot): begin(bot: bot)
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

    // MARK: Förslag på handleden

    private var watchID: String? {
        if let receiver { return receiver.approvedWatch?.uuidString }
        guard let peripheral, peripheral.state == .connected, replyChar != nil else { return nil }
        return peripheral.identifier.uuidString
    }

    func revokeWatch() {
        UserDefaults.standard.removeObject(forKey: Self.approvalKey)
        CharmReceiver.forgetWatch()
        trustedWatch = nil
        clearWatchSession()
        status = "Förslag på klockan är avstängda"
    }

    private func clearWatchSession() {
        challenge = nil
        awaitingCode = false
        proposal = nil
        lastCard = nil
        watchTask?.cancel()
        watchTask = nil
        vitalsTimeout?.cancel()
        vitalsTimeout = nil
        pendingVitals = nil
        conversation = CharmConversation()
    }

    func authorizeWatch(_ input: String) {
        guard let challenge, let id = watchID, challenge.id == id else { return }
        self.challenge = nil
        awaitingCode = false
        guard challenge.expires > Date(), input == challenge.digits else {
            status = "Fel eller utgången kod. Öppna Förslag på klockan igen."
            send("A", "Öppna Förslag igen för en ny kod.")
            return
        }
        trustedWatch = id
        UserDefaults.standard.set(id, forKey: Self.approvalKey)
        status = "Klockan är godkänd för förslag"
        command(.first)
    }

    private func command(_ action: WatchCommand) {
        if action == .reset {
            cancelSpeech()
            send("A", "Nytt samtal")
            return
        }
        if case .vitals(let reading) = action {
            handleVitals(reading)
            return
        }
        if action == .ping { return wake() }
        if case .openNotice(let id) = action { return openNotice(id) }
        if action == .stop {
            guard talking else { return }
            note("Max avbröt på klockan")
            return cancelSpeech()
        }
        if case .noticeShown(let code) = action {
            return note(code == 0 ? "Klockan visade notisen" : "Klockan kunde inte visa notisen (fel \(code))")
        }
        guard let id = watchID, watchTask == nil else { return }
        guard trustedWatch == id else {
            guard action == .first || action == .next else { return }
            let digits = String(Int.random(in: 100000...999999))
            challenge = (id, digits, Date().addingTimeInterval(90))
            awaitingCode = true
            status = "Skriv in koden från din klocka för att visa förslag."
            send("V", digits)
            return
        }
        guard let server = Keychain.load() else { return send("A", "Anslut Butlern i mobilen.") }
        let shown = proposal
        proposal = nil
        watchTask = Task { [weak self] in
            guard let self else { return }
            let backgroundID = UIApplication.shared.beginBackgroundTask(withName: "Klockans förslag", expirationHandler: nil)
            defer {
                if backgroundID != .invalid { UIApplication.shared.endBackgroundTask(backgroundID) }
                if !Task.isCancelled { self.watchTask = nil }
            }
            do {
                let snapshot = try await server.ongoing()
                guard !Task.isCancelled, self.watchID == id, self.trustedWatch == id else { return }
                let pending = (snapshot.cards ?? []).filter { $0.state == .waiting }
                if case .decide(let tag, let yes) = action {
                    guard let shown, shown.accepts(tag, current: pending.first(where: { $0.id == shown.card.id }), now: Date()) else {
                        return self.send("A", "Förslaget har ändrats eller gått ut. Öppna det igen.")
                    }
                    let card = try await server.answer(shown.card.id, yes: yes, mail: yes ? shown.card.mail : nil)
                    guard !Task.isCancelled, self.watchID == id, self.trustedWatch == id else { return }
                    switch card.state {
                    case .no: self.send("A", "Nekat")
                    case .done, .running: self.send("A", "Godkänt")
                    default: self.send("A", "Se resultatet i mobilen.")
                    }
                    return
                }
                guard !pending.isEmpty else { return self.send("A", "Inga väntande förslag") }
                var index = 0
                if action == .next, let last = self.lastCard, let pos = pending.firstIndex(where: { $0.id == last }) {
                    index = (pos + 1) % pending.count
                }
                self.lastCard = pending[index].id
                let limit = self.receiver != nil ? 512 : self.peripheral?.maximumWriteValueLength(for: .withResponse) ?? 512
                guard let next = WatchProposal(pending[index], index: index, total: pending.count, limit: limit, now: Date()) else {
                    return self.send("B", "\(index + 1)/\(pending.count) Öppna det här förslaget i mobilen.")
                }
                self.proposal = next
                self.send("C", next.packet)
            } catch {
                if !Task.isCancelled && self.watchID == id { self.send("A", "Kontrollera förslaget i mobilen.") }
            }
        }
    }

    // MARK: Ett tal

    private func stopBotFetch() {
        botFetch?.cancel()
        botFetch = nil
        askingTurn = nil
    }

    private func begin(bot: WatchBotChoice? = nil) {
        stopBotFetch()
        chosenBot = watchBots?.bot(for: bot)
        unknownBot = bot != nil && chosenBot == nil
        proposal = nil
        watchTask?.cancel()
        watchTask = nil
        vitalsTimeout?.cancel()
        vitalsTimeout = nil
        pendingVitals = nil
        awaitingCode = false
        challenge = nil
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
        if unknownBot {
            // Klockan visar en bot som mobilen inte känner igen. Hellre ett besked än att fel bot svarar.
            refreshWatchBots(force: true)
            return fail("Botlistan har ändrats. Välj bot igen på klockan.")
        }
        if let vitals = WatchVitalsRequest.detect(in: words), watchID != nil {
            pendingVitals = (current, words, vitals)
            vitalsTimeout?.cancel()
            note("Ber klockan mäta \(vitals.label)")
            send("H", vitals.rawValue)
            vitalsTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard let self, !Task.isCancelled, let pending = self.pendingVitals,
                      pending.turn == current else { return }
                self.pendingVitals = nil
                self.vitalsTimeout = nil
                self.note("Klockan svarade inte på mätningen i tid")
                let fallback = WatchVitalsReading.timedOutPrompt(for: pending.question)
                await self.ask(fallback, displayQuestion: pending.question, turn: current)
            }
            return
        }
        Task { await ask(words, turn: current) }
    }

    private func handleVitals(_ reading: WatchVitalsReading) {
        vitalsTimeout?.cancel()
        vitalsTimeout = nil
        guard let pending = pendingVitals, pending.turn == turn else { return }
        pendingVitals = nil
        if reading.status == .cancelled {
            note("Mätningen avbröts på klockan")
            release()
            return
        }
        note("Klockan mätte: \(reading.summary)")
        let prompt = reading.prompt(for: pending.question, requested: pending.request)
        Task { await ask(prompt, displayQuestion: pending.question, turn: pending.turn) }
    }

    private func ask(_ text: String, displayQuestion: String? = nil, turn current: Int) async {
        guard current == turn else { return }
        askingTurn = current
        defer { if askingTurn == current { askingTurn = nil } }
        guard let server = Keychain.load() else {
            return fail("Hittar inte servern (appen är inte parad, eller telefonen har inte låsts upp sedan omstart)")
        }
        let asked = Date()
        if let bot = chosenBot {
            return await askBot(bot, text: text, turn: current, server: server, asked: asked)
        }
        do {
            let voice = CallVoice(rawValue: UserDefaults.standard.string(forKey: "samtalRost") ?? "")?.serverName ?? "mattias"
            let reply = try await server.call(
                text,
                history: conversation.recent(at: Date()),
                localVoice: false,
                voice: voice,
                source: "klocka",
                asked: displayQuestion ?? text,
                id: UUID().uuidString
            )
            guard current == turn else { return note("Kastade ett svar på en äldre fråga") }
            let total = released.map { Date().timeIntervalSince($0) } ?? 0
            note(String(format: "Svar efter %.1f s, totalt %.1f s", Date().timeIntervalSince(asked), total))
            conversation.append(question: displayQuestion ?? text, answer: reply.text, at: Date())
            send("S", reply.text)
            play(reply)
        } catch {
            guard current == turn else { return }
            fail(String(format: "Servern efter %.1f s: ", Date().timeIntervalSince(asked)) + error.localizedDescription)
        }
    }

    /// Frågan går till boten som Max valde på klockan och hamnar i botens chatt, precis som från appen.
    private func askBot(_ bot: (id: String, name: String), text: String, turn current: Int, server: Server, asked: Date) async {
        struct Reply: Decodable { let id: Int?; let text: String? }
        do {
            // Hela texten följer med, så att boten också ser en mätning från klockan.
            try await server.send(text, key: UUID().uuidString, to: bot.id)
            guard current == turn else { return note("Max avbröt innan \(bot.name) svarade") }
            var request = server.answerRequest(bot.id)
            // Förfrågans egen gräns gäller före sessionens, så båda sätts.
            request.timeoutInterval = 180
            let fetch = Task { try await Self.botSession.data(for: request) }
            botFetch = fetch
            defer { if botFetch == fetch { botFetch = nil } }
            let (data, response) = try await fetch.value
            guard current == turn else { return note("Kastade ett svar på en äldre fråga") }
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let reply = try? JSONDecoder().decode(Reply.self, from: data),
                  let answer = reply.text?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else {
                return fail("\(bot.name) svarade inte. Se chatten i appen.")
            }
            note(String(format: "Svar från %@ efter %.1f s", bot.name, Date().timeIntervalSince(asked)))
            let plain = RichText.plain(answer).trimmingCharacters(in: .whitespacesAndNewlines)
            send("S", plain.isEmpty ? "\(bot.name) svarade med något som inte går att visa här. Se chatten i appen." : plain)
            release()
        } catch {
            guard current == turn, !(error is CancellationError) else { return }
            if case ServerError.missing = error {
                refreshWatchBots(force: true)
                return fail("\(bot.name) finns inte längre. Välj en annan bot på klockan.")
            }
            fail(String(format: "%@ efter %.1f s: ", bot.name, Date().timeIntervalSince(asked)) + error.localizedDescription)
        }
    }

    /// Bottarna kan tänka längre än en minut, som är vad den vanliga sessionen väntar.
    nonisolated private static let botSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 190
        return URLSession(configuration: config)
    }()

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
        let samples: Int = 4_000
        let size: Int = samples * 2
        func le32(_ v: Int) -> [UInt8] {
            let b0 = UInt8(v & 0xFF)
            let b1 = UInt8((v >> 8) & 0xFF)
            let b2 = UInt8((v >> 16) & 0xFF)
            let b3 = UInt8((v >> 24) & 0xFF)
            return [b0, b1, b2, b3]
        }
        // Delarna läggs till en i taget: ett långt uttryck tar för lång tid att typkontrollera på en långsam Mac.
        var d = Data()
        d.append(contentsOf: Array("RIFF".utf8))
        d.append(contentsOf: le32(36 + size))
        d.append(contentsOf: Array("WAVEfmt ".utf8))
        d.append(contentsOf: le32(16))
        d.append(contentsOf: [UInt8(1), 0, 1, 0])
        d.append(contentsOf: le32(8_000))
        d.append(contentsOf: le32(16_000))
        d.append(contentsOf: [UInt8(2), 0, 16, 0])
        d.append(contentsOf: Array("data".utf8))
        d.append(contentsOf: le32(size))
        d.append(Data(count: size))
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
    @State private var approvalCode = ""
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
                    Text("Öppna Butlern på klockan. Håll in skärmen eller övre knappen och släpp när du pratat klart. Butlern minns de senaste sex frågorna i fem minuter. Svep nedåt för ett nytt samtal eller uppåt för förslag.")
                }
                if charm.enabled && (charm.awaitingCode || charm.trustedWatch != nil) {
                    Section("Förslag på klockan") {
                        if charm.awaitingCode {
                            TextField("Sex siffror från klockan", text: $approvalCode)
                                .keyboardType(.numberPad)
                                .onChange(of: approvalCode) {
                                    let clean = String(approvalCode.filter(\.isNumber).prefix(6))
                                    if approvalCode != clean { approvalCode = clean }
                                }
                            Button("Tillåt förslag på den här klockan") {
                                charm.authorizeWatch(approvalCode)
                                approvalCode = ""
                            }.disabled(approvalCode.count != 6)
                        }
                        if charm.trustedWatch != nil {
                            Button("Ta bort klockans åtkomst", role: .destructive) { charm.revokeWatch() }
                        }
                    }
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
