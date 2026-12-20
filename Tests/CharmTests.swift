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

    func testFollowupExpiresAndKeepsOnlySixTurns() {
        var history = CharmConversation()
        let date = Date(timeIntervalSince1970: 1000)
        for i in 1...8 { history.append(question: "\(i)", answer: "Svar", at: date) }
        XCTAssertEqual(history.recent(at: date).map(\.question), ["3", "4", "5", "6", "7", "8"])
        XCTAssertTrue(history.recent(at: date.addingTimeInterval(300)).isEmpty)
        history.append(question: "Ny", answer: "Start", at: date.addingTimeInterval(301))
        XCTAssertEqual(history.recent(at: date.addingTimeInterval(302)).count, 1)
    }

    func testApprovalNeedsCompleteUnchangedAndUnexpiredCard() throws {
        let now = Date()
        let card = Card(id: 5, title: "Möte", text: "Flytta mötet en timme?", state: .waiting)
        let item = try XCTUnwrap(WatchProposal(card, index: 0, total: 1, limit: 512, now: now))
        XCTAssertTrue(item.packet.hasPrefix(item.tag))
        XCTAssertTrue(item.accepts(item.tag, current: card, now: now))
        XCTAssertFalse(item.accepts(item.tag, current: card, now: now.addingTimeInterval(120)))
        XCTAssertFalse(item.accepts("okänt", current: card, now: now))
        XCTAssertFalse(item.accepts(item.tag, current: nil, now: now))
        var changed = card
        changed.instruction = "Ändrat uppdrag"
        XCTAssertFalse(item.accepts(item.tag, current: changed, now: now))
        XCTAssertNil(WatchProposal(card, index: 0, total: 1, limit: 20, now: now))
        changed.blocked = "Vänta"
        XCTAssertNil(WatchProposal(changed, index: 0, total: 1, limit: 512, now: now))
        XCTAssertEqual(WatchCommand(Data([0x11]) + Data(item.tag.utf8)), .decide(item.tag, true))
        XCTAssertEqual(WatchCommand(Data([0x12]) + Data(item.tag.utf8)), .decide(item.tag, false))
        XCTAssertNil(WatchCommand(Data([0x11])))
        XCTAssertNil(WatchCommand(Data([0x10, 0x11])))
        XCTAssertNil(WatchCommand(Data([0x01])))
    }

    func testCharmLinkOpensTheTestScreen() {
        let chat = ChatModel(demo: true)
        chat.follow(URL(string: "butlern://charm")!)
        XCTAssertTrue(chat.showCharm)
    }
}
