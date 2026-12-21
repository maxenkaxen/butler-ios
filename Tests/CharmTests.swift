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
        XCTAssertEqual(CharmPacket(Data([0x01])), .start(bot: nil))
        XCTAssertEqual(CharmPacket(Data([0x01, 7, 2])), .start(bot: WatchBotChoice(list: 7, index: 2)))
        XCTAssertEqual(CharmPacket(Data([0x01, 7, 0])), .start(bot: nil))
        XCTAssertEqual(CharmPacket(Data([0x01, 7])), .start(bot: nil))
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
        XCTAssertEqual(WatchCommand(Data([0x15])), .ping)
        XCTAssertNil(WatchCommand(Data([0x15, 0x00])))
        XCTAssertEqual(WatchCommand(Data([0x16]) + Data("42".utf8)), .openNotice(42))
        XCTAssertNil(WatchCommand(Data([0x16])))
        XCTAssertNil(WatchCommand(Data([0x16]) + Data("4a".utf8)))
        XCTAssertNil(WatchCommand(Data([0x16]) + Data("１２".utf8)))
        XCTAssertEqual(WatchCommand(Data([0x16]) + Data("1234567890".utf8)), .openNotice(1234567890))
        XCTAssertNil(WatchCommand(Data([0x16]) + Data("12345678901234567890".utf8)))
        XCTAssertEqual(WatchCommand(Data([0x17]) + Data("0".utf8)), .noticeShown(0))
        let list = WatchBotList([("butlern", "Butlern"), ("a1", "Vera"), ("b2", "Kim|Lab\nNy"), ("c3", "  ")], main: "butlern")
        XCTAssertEqual(list.names, ["Vera", "Kim/Lab Ny"])
        XCTAssertEqual(WatchBotList.clean("\n\t"), "")
        XCTAssertEqual(WatchBotList.clean("Åsa Örnsköldsvik-Ängel"), "Åsa Örnsköldsvi")
        XCTAssertLessThanOrEqual(WatchBotList.clean("ÅÄÖåäöÅÄÖåäöÅÄÖ").utf8.count, 23)
        let many = WatchBotList((1...20).map { ("id\($0)", "Botnamn nummer \($0)") }, main: "butlern")
        XCTAssertLessThanOrEqual(many.message.utf8.count, WatchBotList.bytes)
        XCTAssertLessThanOrEqual(many.ids.count, WatchBotList.limit)
        XCTAssertEqual(WatchCommand(Data([0x19])), .stop)
        XCTAssertNotEqual(list.tag, 0)
        XCTAssertEqual(list.message, "\(list.tag)|Vera|Kim/Lab Ny")
        XCTAssertEqual(list.bot(for: WatchBotChoice(list: list.tag, index: 2))?.id, "b2")
        XCTAssertNil(list.bot(for: WatchBotChoice(list: list.tag, index: 3)))
        XCTAssertNil(list.bot(for: WatchBotChoice(list: list.tag &+ 1, index: 1)))
        XCTAssertNil(WatchBotList([], main: "butlern").bot(for: WatchBotChoice(list: 1, index: 1)))
        XCTAssertEqual(WatchCommand(Data([0x17]) + Data("-13".utf8)), .noticeShown(-13))
        XCTAssertNil(WatchCommand(Data([0x17])))
        XCTAssertNil(WatchCommand(Data([0x17]) + Data("x".utf8)))
    }

    func testCharmLinkOpensTheTestScreen() {
        let chat = ChatModel(demo: true)
        chat.follow(URL(string: "butlern://charm")!)
        XCTAssertTrue(chat.showCharm)
    }

    func testVitalsRequestDetectionAvoidsFalsePositives() {
        XCTAssertEqual(WatchVitalsRequest.detect(in: "Kolla min puls"), .pulse)
        XCTAssertEqual(WatchVitalsRequest.detect(in: "Vad har jag för hjärtfrekvens just nu?"), .pulse)
        XCTAssertEqual(WatchVitalsRequest.detect(in: "Hur är min stress?"), .stress)
        XCTAssertEqual(WatchVitalsRequest.detect(in: "Är jag stressad?"), .stress)
        XCTAssertEqual(WatchVitalsRequest.detect(in: "Kolla pulsen och stressen"), .both)
        XCTAssertNil(WatchVitalsRequest.detect(in: "Det var en ren impuls"))
        XCTAssertNil(WatchVitalsRequest.detect(in: "Vad är min adress?"))
        XCTAssertNil(WatchVitalsRequest.detect(in: "Vad blir det för väder imorgon?"))
    }

    func testVitalsPacketDecodingAndPrompt() throws {
        // OK: bpm=72, stress=28 (HRV), rmssd=54 ms, quality=92
        let ok = Data([0x20, 0x00, 0x0F, 72, 28, 54, 0, 92])
        guard case .vitals(let reading) = WatchCommand(ok) else {
            return XCTFail("Förväntade vitals-kommando")
        }
        XCTAssertEqual(reading.status, .ok)
        XCTAssertEqual(reading.bpm, 72)
        XCTAssertEqual(reading.stress, 28)
        XCTAssertTrue(reading.stressFromHRV)
        XCTAssertEqual(reading.rmssdMs, 54)
        XCTAssertEqual(reading.quality, 92)
        let prompt = reading.prompt(for: "Kolla puls och stress", requested: .both)
        XCTAssertTrue(prompt.contains("72 slag/min"))
        XCTAssertTrue(prompt.contains("28 av 100"))
        XCTAssertTrue(prompt.contains("måttlig"))

        let noContact = try XCTUnwrap(WatchVitalsReading(Data([0x20, 0x01, 0, 0, 0, 0, 0, 0])))
        XCTAssertEqual(noContact.status, .noContact)
        XCTAssertNil(noContact.bpm)
        XCTAssertTrue(noContact.prompt(for: "Kolla pulsen", requested: .pulse).contains("pulskontakt"))

        let cancelled = try XCTUnwrap(WatchVitalsReading(Data([0x20, 0x04, 0, 0, 0, 0, 0, 0])))
        XCTAssertEqual(cancelled.status, .cancelled)
        XCTAssertNil(WatchVitalsReading(Data([0x20, 0x00, 0x01])))
        XCTAssertNil(WatchVitalsReading(Data([0x20, 0x99, 0, 0, 0, 0, 0, 0])))
    }
}
