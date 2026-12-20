import XCTest
@testable import Butlern

@MainActor final class CharmTests: XCTestCase {
    /// Facit från kodaren i verktyg/charm/charm-pc.py, som en riktig ESP32-charm ska följa.
    func testADPCMMatchesTheCharmEncoder() {
        var decoder = CharmADPCM()
        let bytes: [UInt8] = [127, 119, 119, 119, 7, 137, 168, 12, 169, 154, 218, 129]
        let expected: [Int16] = [-11, 19, 82, 218, 511, 1142, 2499, 5409, 11645, 12536, 10105, 9369,
                                 8700, 5657, 676, 1345, -480, -3247, -5763, -7135, -9213, -13371, -11711, -12214]
        XCTAssertEqual(decoder.decode(bytes), expected)
    }

    func testDecoderContinuesAcrossPacketsAndResets() {
        let bytes: [UInt8] = [127, 119, 119, 119, 7, 137, 168, 12, 169, 154, 218, 129]
        var whole = CharmADPCM()
        let once = whole.decode(bytes)
        var split = CharmADPCM()
        XCTAssertEqual(split.decode(bytes[0..<5]) + split.decode(bytes[5...]), once)
        split.reset()
        XCTAssertEqual(split.decode(bytes), once)
    }

    func testPackets() {
        XCTAssertEqual(CharmPacket(Data([0x01])), .start)
        XCTAssertEqual(CharmPacket(Data([0x02, 7, 0xAB, 0xCD])), .audio(seq: 7, adpcm: Data([0xAB, 0xCD])))
        XCTAssertEqual(CharmPacket(Data([0x02, 9])), .audio(seq: 9, adpcm: Data()))
        XCTAssertEqual(CharmPacket(Data([0x03])), .end)
        XCTAssertEqual(CharmPacket(Data([0x02])), .unknown)
        XCTAssertEqual(CharmPacket(Data()), .unknown)
    }

    func testWatchFramesPreserveSwedishTextAcrossPackets() {
        let message = "Hur mår du? 🌊"
        let packets = CharmText.frames("S", message, limit: 4)
        XCTAssertTrue(packets.allSatisfy { $0.count <= 4 })
        XCTAssertTrue(packets.dropLast().allSatisfy { $0.first == 0x73 })
        XCTAssertEqual(packets.last?.first, 0x53)
        let bytes = packets.flatMap { $0.dropFirst() }
        XCTAssertEqual(String(bytes: bytes, encoding: .utf8), message)
        XCTAssertEqual(CharmText.frames("R", "", limit: 20), [Data([0x52])])
        XCTAssertTrue(CharmText.frames("T", message, limit: 1).isEmpty)
    }

    func testLongWatchReplyEndsAtWholeCharacter() {
        let text = String(repeating: "å", count: 300)
        let packets = CharmText.frames("S", text, limit: 185)
        let bytes = packets.flatMap { $0.dropFirst() }
        XCTAssertEqual(String(bytes: bytes, encoding: .utf8), String(text.prefix(255)))
    }

    func testCharmLinkOpensTheTestScreen() {
        let chat = ChatModel(demo: true)
        chat.follow(URL(string: "butlern://charm")!)
        XCTAssertTrue(chat.showCharm)
    }
}
