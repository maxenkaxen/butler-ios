import CoreBluetooth
import Foundation

/// Frivillig reservväg för en klocka som iOS redan känner som en annan sorts tillbehör.
/// Samma ljudpaket som för charmen, med telefonen som Bluetooth-server.
@MainActor
final class CharmReceiver: NSObject, CBPeripheralManagerDelegate {
    private static let service = CBUUID(string: "8F743F55-8695-4698-B618-BA8D8E96F153")
    /// Klockan som Max har godkänt med siffrorna. Den behöver inte godkännas igen.
    private static let knownKey = "charm.kandKlocka"
    /// Mobilen har själv anslutit till klockan och håller länken; klockan använder tjänsten över den.
    private var bridged = false
    private weak var owner: Charm?
    private var radio: CBPeripheralManager?
    private var output: CBMutableCharacteristic?
    private var watch: CBCentral?
    private var approved = false
    var approvedWatch: UUID? { approved ? watch?.identifier : nil }
    private var queue: [Data] = []
    private var timeout: Task<Void, Never>?

    /// Nästa gång måste klockan godkännas med siffrorna igen.
    static func forgetWatch() { UserDefaults.standard.removeObject(forKey: knownKey) }

    func open(_ charm: Charm, bridged: Bool = false) {
        owner = charm
        self.bridged = bridged
        radio = CBPeripheralManager(delegate: self, queue: nil)
    }

    func close() {
        timeout?.cancel()
        watch = nil
        queue.removeAll()
        approved = false
        if let radio, radio.state == .poweredOn {
            radio.stopAdvertising()
            radio.removeAllServices()
        }
        radio?.delegate = nil
        radio = nil
        output = nil
        owner = nil
    }

    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            guard peripheral === radio else { return }
            if peripheral.state != .poweredOn {
                reset()
                owner?.watchState("Väntar på Bluetooth")
                return
            }
            let input = CBMutableCharacteristic(type: Charm.speech, properties: [.write, .writeWithoutResponse],
                                                value: nil, permissions: [.writeEncryptionRequired])
            let reply = CBMutableCharacteristic(type: Charm.reply, properties: [.notify, .notifyEncryptionRequired],
                                               value: nil, permissions: [])
            output = reply
            let service = CBMutableService(type: Self.service, primary: true)
            service.characteristics = [input, reply]
            peripheral.add(service)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === radio else { return }
            if let error { owner?.watchState("Kunde inte öppna anslutningen. " + error.localizedDescription) }
            else { advertise() }
        }
    }

    private func advertise() {
        guard let radio, radio.state == .poweredOn, !radio.isAdvertising else { return }
        radio.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.service]])
        owner?.watchState(bridged ? "Ansluten. Väntar på Butlern på klockan." : "Tryck på Sök iPhone på klockan. Ha den här sidan öppen.")
    }

    nonisolated func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        MainActor.assumeIsolated {
            guard peripheral === radio, let error else { return }
            owner?.watchState("Bluetooth kunde inte starta. " + error.localizedDescription)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                                       didSubscribeTo characteristic: CBCharacteristic) {
        MainActor.assumeIsolated {
            // Samma klocka kan prenumerera igen efter ett avbrott som iOS inte rapporterade.
            guard peripheral === radio, characteristic.uuid == Charm.reply,
                  watch == nil || watch?.identifier == central.identifier else { return }
            if watch != nil { reset() }
            watch = central
            radio?.stopAdvertising()
            let digits = String(Int.random(in: 1000...9999))
            if UserDefaults.standard.string(forKey: Self.knownKey) == central.identifier.uuidString {
                // Samma klocka som förut: inga siffror. Känner klockan inte igen mobilen
                // visar den siffrorna och Max trycker en gång på klockan.
                approved = true
                owner?.watchState("Redo. Visar klockan \(digits), tryck på klockan en gång.")
                send("K", digits)
                send("R", "")
                let id = central.identifier
                timeout = Task { [weak self] in
                    for _ in 0..<3 {
                        do { try await Task.sleep(for: .seconds(2)) } catch { return }
                        guard let self, self.watch?.identifier == id else { return }
                        self.send("K", digits)
                        self.send("R", "")
                    }
                    // Besked väntar tills klockan hunnit ta emot godkännandet.
                    guard let self, self.watch?.identifier == id else { return }
                    self.owner?.watchState("Redo. Håll in på klockan och prata.")
                    self.owner?.watchReady()
                }
                return
            }
            owner?.watchState("Jämför siffrorna med klockan", digits: digits)
            send("P", digits)
            timeout = Task { [weak self] in
                // Klockan kan behöva ett ögonblick för att registrera lyssnaren.
                for _ in 0..<3 {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    guard let self, !self.approved else { return }
                    self.send("P", digits)
                }
                do { try await Task.sleep(for: .seconds(39)) } catch { return }
                guard let self, !self.approved else { return }
                self.reset()
                self.advertise()
            }
        }
    }

    func accept() {
        guard watch != nil, !approved, owner?.watchDigits != nil else { return }
        timeout?.cancel()
        approved = true
        if let watch { UserDefaults.standard.set(watch.identifier.uuidString, forKey: Self.knownKey) }
        send("R", "")
        owner?.watchState("Redo. Håll in på klockan och prata.")
        owner?.watchReady()
    }

    private func reset() {
        timeout?.cancel()
        watch = nil
        approved = false
        queue.removeAll()
        owner?.cancelSpeech()
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                                       didUnsubscribeFrom characteristic: CBCharacteristic) {
        MainActor.assumeIsolated {
            guard peripheral === radio, central.identifier == watch?.identifier else { return }
            reset()
            advertise()
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated {
            guard let first = requests.first else { return }
            guard peripheral === radio, approved, let watch,
                  requests.allSatisfy({ $0.central.identifier == watch.identifier &&
                      $0.characteristic.uuid == Charm.speech && $0.offset == 0 }) else {
                peripheral.respond(to: first, withResult: .insufficientAuthorization)
                return
            }
            guard requests.allSatisfy({ ($0.value?.count ?? 0) > 0 && ($0.value?.count ?? 0) <= 512 }) else {
                peripheral.respond(to: first, withResult: .invalidAttributeValueLength)
                return
            }
            peripheral.respond(to: first, withResult: .success)
            for request in requests {
                if let data = request.value { owner?.receive(data) }
            }
        }
    }

    func send(_ kind: Character, _ text: String) {
        guard let watch, approved || kind == "P" || kind == "K" else { return }
        queue.append(contentsOf: CharmText.frames(kind, text, limit: watch.maximumUpdateValueLength))
        drain()
    }

    private func drain() {
        guard let radio, let output, let watch else { return }
        while let packet = queue.first {
            guard radio.updateValue(packet, for: output, onSubscribedCentrals: [watch]) else { break }
            queue.removeFirst()
        }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            if peripheral === radio { drain() }
        }
    }
}
