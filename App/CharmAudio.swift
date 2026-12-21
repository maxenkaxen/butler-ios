import Foundation

/// Ljudet från charmen: IMA ADPCM, 16 kHz mono, 4 bitar per prov (8 kB/s), lågt halvbyte först.
/// Ren logik utan Bluetooth, så att den går att testa i enhetstesterna.
struct CharmADPCM {
    private(set) var predictor: Int = 0
    private(set) var index: Int = 0

    private static let steps: [Int] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
        50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307,
        337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
        2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
        15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
    ]
    private static let moves: [Int] = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]

    mutating func reset() { predictor = 0; index = 0 }

    private mutating func sample(_ nibble: Int) -> Int16 {
        let step = Self.steps[index]
        var diff = step >> 3
        if nibble & 1 != 0 { diff += step >> 2 }
        if nibble & 2 != 0 { diff += step >> 1 }
        if nibble & 4 != 0 { diff += step }
        if nibble & 8 != 0 { diff = -diff }
        predictor = min(32767, max(-32768, predictor + diff))
        index = min(88, max(0, index + Self.moves[nibble]))
        return Int16(predictor)
    }

    mutating func decode(_ bytes: some Sequence<UInt8>) -> [Int16] {
        var out: [Int16] = []
        for byte in bytes {
            out.append(sample(Int(byte & 0x0F)))
            out.append(sample(Int(byte >> 4)))
        }
        return out
    }
}

/// Ett paket från charmen. Första byten säger vad det är.
enum CharmPacket: Equatable {
    /// Knappen trycktes in: nytt tal börjar. `bot` är listans märke och platsen i den, när Max valt en bot.
    case start(bot: WatchBotChoice?)
    /// Ljud medan knappen hålls in. `seq` räknar 0–255 och visar om något paket tappats.
    case audio(seq: UInt8, adpcm: Data)
    /// Knappen släpptes.
    case end
    case unknown

    init(_ data: Data) {
        let bytes = [UInt8](data)
        switch bytes.first {
        case 0x01: self = .start(bot: bytes.count == 3 && bytes[2] > 0 ? WatchBotChoice(list: bytes[1], index: Int(bytes[2])) : nil)
        case 0x02 where bytes.count >= 2: self = .audio(seq: bytes[1], adpcm: Data(bytes.dropFirst(2)))
        case 0x03: self = .end
        default: self = .unknown
        }
    }
}

/// Ett stort svar delas upp på reservvägen. Gemener betyder att mer text följer.
/// Klockan sätter ihop byteföljden innan den läser UTF-8.
enum CharmText {
    static func frames(_ kind: Character, _ text: String, limit: Int) -> [Data] {
        guard limit >= 2, let end = kind.asciiValue else { return [] }
        var bytes = Array(text.utf8.prefix(511))
        while String(bytes: bytes, encoding: .utf8) == nil { bytes.removeLast() }
        var packets: [Data] = []
        var offset = 0
        repeat {
            let count = min(limit - 1, bytes.count - offset)
            let next = offset + count
            var packet = Data([next == bytes.count ? end : end | 0x20])
            packet.append(contentsOf: bytes[offset..<next])
            packets.append(packet)
            offset = next
        } while offset < bytes.count
        return packets
    }
}
