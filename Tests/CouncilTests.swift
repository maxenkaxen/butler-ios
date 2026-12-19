import XCTest
@testable import Butlern

@MainActor final class CouncilTests: XCTestCase {
    func testInviteIsLimitedAndUsedOnce() throws {
        let chat = ChatModel(demo: true)
        var invite = CouncilInvite(cavalry: true)
        for id in ["gry", "posten", "lotsen"] { invite.toggle(id, bot: true) }
        XCTAssertEqual(invite.bots, ["gry", "posten"])
        invite.toggle("gry", bot: true)
        XCTAssertEqual(invite.bots, ["posten"])
        invite.toggle("gemini-4-neon", bot: false)
        XCTAssertTrue(JSONSerialization.isValidJSONObject(invite.body))
        chat.draft.invite = invite
        chat.send("Gör en plan", invite: invite)
        let row = try XCTUnwrap(chat.rows.last)
        XCTAssertEqual(row.invite, invite)
        XCTAssertFalse(chat.draft.invite.active)
        chat.send("Och sen?")
        XCTAssertNil(chat.rows.last?.invite)
    }

    func testMeetingLivesInOneThreadAndEnds() throws {
        let chat = ChatModel(demo: true)
        let data = #"data: {"type":"meeting","bot":"nova","meeting":{"step":"Granskar","members":[{"bot":"nova","model":"a","name":"Nova","task":"Leder","status":"Väntar"},{"bot":"gry","name":"Gry","model":"b","task":"Kollar","status":"Granskar"}]}}"#
        chat.handle(try XCTUnwrap(ServerEvent(line: data)))
        let pair = try XCTUnwrap(chat.beachMeetings.first)
        XCTAssertEqual(pair.bots, ["nova", "gry"])
        XCTAssertEqual(pair.meeting.current, "Granskar")
        let bots = pair.bots.map { BotProfile(id: $0, name: $0, shape: "cloud", persona: "") }
        let figures = Beach.figures(bots, talking: nil, expression: { _ in .idle }, keyboard: false,
                                    size: CGSize(width: 402, height: 874), top: 60, meetings: [pair])
        XCTAssertEqual(figures[0].partner, 1)
        XCTAssertEqual(figures[1].partner, -1)
        XCTAssertNil(figures[0].seat)
        chat.handle(try XCTUnwrap(ServerEvent(line: #"data: {"type":"meeting","bot":"nova","meeting":null}"#)))
        XCTAssertTrue(chat.meetings.isEmpty)
    }

    func testBeachHobbiesYieldToWork() throws {
        let bots = ["gry", "posten", "lotsen"].map { BotProfile(id: $0, name: $0, shape: "cloud", persona: "") }
        let figures = Beach.figures(bots, talking: nil, expression: { _ in .idle }, keyboard: false,
                                    size: CGSize(width: 402, height: 874), top: 60)
        var motion = FigureMotion(figures[0], at: 0)
        let seat = try XCTUnwrap(figures[0].seat)
        let slot = try XCTUnwrap((2..<14).first { s in
            let t = Double(s) * 42 - motion.beat * 11 + 2
            return BeachActivity.pick(seat: seat, beat: motion.beat, time: t, night: 0).propCode > 0
        })
        let start = Double(slot) * 42 - motion.beat * 11 + 2
        for step in 1...90 {
            motion.step(figures[0], at: start + Double(step) / 30, 1 / 30)
        }
        XCTAssertGreaterThan(motion.propKind, 0)
        XCTAssertGreaterThan(motion.propAlpha, 0.9)
        var busy = figures[0]
        busy.expression = .thinking
        for step in 91...150 {
            motion.step(busy, at: start + Double(step) / 30, 1 / 30)
        }
        XCTAssertLessThan(motion.propAlpha, 0.01)
    }

    func testWidgetPrefersCommonGroupAndShortcutsCarryNoText() {
        let base = "group.se.butlern.app"
        XCTAssertEqual(BotShelf.candidates(["group.other", base, base + ".TEAM"], [base + ".TEAM"]), [base + ".TEAM", base])
        let bot = ShelfBot(id: "nova", name: "Privat namn", shape: "star", news: true)
        let value = BotShelf.shortcuts([bot])
        XCTAssertEqual(value, "nova:star")
        let items = BotShelf.decodeShortcuts(value + ",nova:star,../:dog,x?y:shell")
        XCTAssertEqual(items.map(\.id), ["nova"])
        XCTAssertFalse(items[0].news)
        XCTAssertEqual(BotShelf.forWidget([], shortcuts: value), items)
        XCTAssertEqual(BotShelf.forWidget([bot], shortcuts: value), [bot])
    }

    func testCompareUsesMatchingFormatAndSkipsUndo() {
        func turn(_ name: String, mobile: Bool = false, undone: Bool = false) -> CodeTurn {
            CodeTurn(prompt: "", answer: "", outcome: undone ? "undone" : nil,
                     preview: CodePreview(file: name, sketch: false, mobile: mobile))
        }
        let project = CodeProject(id: "id", title: "", lead: "", helpers: [], revision: 1, updated: 0, stage: .ready,
                                  count: 0, history: [turn("a"), turn("b", mobile: true), turn("c", undone: true), turn("d")])
        XCTAssertNil(project.previousPreview(for: 0))
        XCTAssertNil(project.previousPreview(for: 1))
        XCTAssertNil(project.previousPreview(for: 2))
        XCTAssertEqual(project.previousPreview(for: 3)?.file, "a")
        XCTAssertEqual(DesignComparison.fraction(-12, width: 300), 0)
        XCTAssertEqual(DesignComparison.fraction(120, width: 240), 0.5)
        XCTAssertEqual(DesignComparison.fraction(300, width: 240), 1)
    }
}
