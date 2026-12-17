import XCTest
@testable import Butlern

@MainActor final class InteractionTests: XCTestCase {
    func testSunFollowsTheDayAndSinksWhenSomethingIsSent() {
        let radius = SunPath.radius
        XCTAssertEqual(SunPath.height(13), 1, accuracy: 0.001)
        XCTAssertLessThan(SunPath.center(13, sink: 0) + radius, 0, "Mitt på dagen svävar solen fritt över linjen")
        XCTAssertLessThan(abs(SunPath.center(17.9, sink: 0)), 6, "På kvällen är den halv, som i ikonen")
        for hour in [0, 5.9, 20.1, 23.5] {
            XCTAssertGreaterThan(SunPath.center(hour, sink: 0), radius, "På natten är den under linjen")
        }
        for hour in stride(from: 0.0, to: 24, by: 0.5) {
            XCTAssertGreaterThan(SunPath.center(hour, sink: 1), radius, "Efter en skickad fråga är den alltid nere")
        }
    }

    func testEachChatKeepsItsOutlook() {
        let chat = ChatModel(demo: true)
        chat.useOutlook(.paris)
        XCTAssertTrue(chat.chosenOutlook)
        XCTAssertEqual(chat.outlook, .paris)
        chat.go("a")
        chat.useOutlook(.tokyo)
        chat.go("b")
        chat.useOutlook(.rome)
        chat.go("a")
        XCTAssertEqual(chat.outlook, .tokyo)
    }

    func testDragCarriesOnlyAnIdAndOnlyWorksInOriginalConversation() throws {
        let chat = ChatModel(demo: true)
        chat.go("a")
        chat.merge([
            Message(id: 1, bot: "a", role: "user", text: "En fråga"),
            Message(id: 2, bot: "a", role: "assistant", text: "En privat rad"),
        ])
        let mine = AnswerTicket(row: chat.rows[0].id, visit: chat.visit)
        let reply = AnswerTicket(row: chat.rows[1].id, visit: chat.visit)
        let drag = try JSONEncoder().encode(reply)
        XCTAssertFalse(String(decoding: drag, as: UTF8.self).contains("privat"))
        XCTAssertFalse(chat.takeAlong(mine, to: .code))
        XCTAssertTrue(chat.takeAlong(reply, to: .code))
        XCTAssertEqual(chat.passage?.destination, .code)
        XCTAssertEqual(chat.passage?.text, "En privat rad")
        XCTAssertEqual(chat.open, "a")
        XCTAssertTrue(chat.draft.text.isEmpty)
        chat.passage = nil
        chat.go("b")
        chat.go("a")
        XCTAssertFalse(chat.takeAlong(reply, to: .bots))
    }

    func testPassagePreservesBothDraftsAndNeverSends() {
        let chat = ChatModel(demo: true)
        chat.draft.text = "Mina anteckningar"
        chat.go("a")
        chat.draft.text = "Fråga på gång"
        XCTAssertTrue(chat.insertPassage("  Ett svar  ", into: nil))
        XCTAssertNil(chat.open)
        XCTAssertEqual(chat.draft.text, "Mina anteckningar\n\nFrån ett tidigare svar\n«Ett svar»\n\n")
        XCTAssertTrue(chat.rows.isEmpty)
        chat.go("a")
        XCTAssertEqual(chat.draft.text, "Fråga på gång")
        XCTAssertFalse(chat.insertPassage(String(repeating: "a", count: 8000), into: nil))
        XCTAssertEqual(chat.open, "a")
        XCTAssertEqual(chat.draft.text, "Fråga på gång")
    }

    func testPickingAndChangingBeachLeader() {
        var party = Beach.Party()
        party.toggle("a")
        XCTAssertTrue(party.ids.isEmpty)
        party.begin()
        party.toggle("a")
        XCTAssertFalse(party.ready)
        for id in ["b", "c", "d"] { party.toggle(id) }
        XCTAssertEqual(party.ids, ["a", "b", "c"])
        party.toggle("a")
        XCTAssertEqual(party.ids.first, "b")
        XCTAssertTrue(party.ready)
        party.keep(["c", "d"])
        XCTAssertFalse(party.ready)
        XCTAssertTrue(party.choosing)
        party.keep(["c"])
        XCTAssertFalse(party.choosing)
        XCTAssertTrue(party.ids.isEmpty)
    }

    func testGatherUsesFirstBotAndLeavesPrivateDraftAlone() async throws {
        let chat = ChatModel(demo: true)
        var party = Beach.Party()
        party.begin()
        for name in ["Nova", "Atlas", "Mio"] {
            var bot = BotDraft()
            bot.name = name
            bot.persona = "Hjälper till med resor"
            let error = await chat.saveBot(bot, existing: nil)
            XCTAssertNil(error)
            party.toggle(try XCTUnwrap(chat.open))
            chat.backToBots()
        }
        let host = try XCTUnwrap(party.ids.first)
        chat.go(host, asBot: true)
        chat.draft.text = "Bara för Nova"
        chat.backToBots()
        XCTAssertFalse(chat.gather(party))
        XCTAssertTrue(chat.botDirectory)
        chat.go(host, asBot: true)
        XCTAssertEqual(chat.draft.text, "Bara för Nova")
        XCTAssertFalse(chat.draft.invite.active)
        chat.draft.text = ""
        chat.backToBots()
        XCTAssertTrue(chat.gather(party))
        XCTAssertTrue(chat.botThread)
        XCTAssertEqual(chat.open, host)
        XCTAssertEqual(chat.draft.invite.bots, Array(party.ids.dropFirst()))
        XCTAssertTrue(chat.rows.isEmpty)
    }

    func testIdleBotsLookTowardsWaterAndSelectedOnesStandUp() {
        let bots = ["a", "b"].map { BotProfile(id: $0, name: $0, shape: "cloud", persona: "", state: "idle") }
        let size = CGSize(width: 402, height: 874)
        let splash = Beach.Splash(x: 0.5, y: 0.44, at: 1)
        let figures = Beach.figures(bots, talking: nil, expression: { _ in .idle },
                                    keyboard: false, size: size, top: 60, splash: splash)
        XCTAssertGreaterThan(figures[0].whereToLook, 0)
        XCTAssertLessThan(figures[1].whereToLook, 0)
        var party = Beach.Party()
        party.begin()
        party.toggle("b")
        let chosen = Beach.figures(bots, talking: nil, expression: { _ in .idle },
                                   keyboard: false, size: size, top: 60, party: party, splash: splash)
        XCTAssertLessThan(chosen[1].foot, figures[1].foot)
        XCTAssertNil(chosen[1].splash)
        XCTAssertLessThan(chosen[0].shade, chosen[1].shade)
    }

    func testNewProjectOnlyGetsTheChosenTextOnce() async {
        let workspace = CodeWorkspace()
        workspace.newProject(with: "Avbrutet")
        workspace.panel = nil
        workspace.newProject()
        let created = await workspace.save("settings", project: nil, at: nil)
        XCTAssertTrue(created)
        XCTAssertTrue(workspace.draft.isEmpty)
        workspace.panel = nil
        workspace.back()
        workspace.newProject(with: "Idé från chatten")
        let saved = await workspace.save("settings", project: nil, at: nil)
        XCTAssertTrue(saved)
        XCTAssertEqual(workspace.draft, "Idé från chatten")
        XCTAssertTrue(workspace.selected?.history?.isEmpty == true)
        workspace.panel = nil
        workspace.back()
        workspace.newProject()
        await workspace.save("settings", project: nil, at: nil)
        XCTAssertTrue(workspace.draft.isEmpty)
    }

    func testProjectSpotlightSkipsUndoneWork() async throws {
        let workspace = CodeWorkspace()
        await workspace.load(from: nil)
        var project = try XCTUnwrap(workspace.projects?.first)
        project.history = [
            CodeTurn(prompt: "Ett", answer: "Första", outcome: "saved"),
            CodeTurn(prompt: "Två", answer: "Andra", outcome: "undone"),
        ]
        XCTAssertEqual(project.recentTurn?.answer, "Första")
        XCTAssertNil(project.summary.recentTurn)
    }
}
