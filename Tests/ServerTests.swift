import XCTest
@testable import Butlern

final class ServerTests: XCTestCase {
    func testLinkGivesAddressAndToken() {
        let server = Server(link: " https://exempel.ts.net:8443/pair?token=a%2Bb%3D \n")
        XCTAssertEqual(server?.base.absoluteString, "https://exempel.ts.net:8443")
        XCTAssertEqual(server?.token, "a+b=")
    }

    func testOtherLinksAreRefused() {
        for link in ["", "hej", "http://exempel.ts.net/pair?token=x", "https://exempel.ts.net/pair", "https://exempel.ts.net/?token=x"] {
            XCTAssertNil(Server(link: link), link)
        }
    }

    func testEventLines() {
        XCTAssertNil(ServerEvent(line: ": ping"))
        let event = ServerEvent(line: #"data: {"type":"message","bot":"butlern","message":{"id":7,"ts":1,"bot":"butlern","role":"assistant","text":"Hej","files":[]}}"#)
        XCTAssertEqual(event?.message?.text, "Hej")
        XCTAssertEqual(ServerEvent(line: #"data: {"type":"state","bot":"butlern","state":"work","turn":"work","doing":"Öppnar kalendern"}"#)?.doing, "Öppnar kalendern")
        XCTAssertNil(ServerEvent(line: #"data: {"type":"state","bot":"butlern","state":"idle","turn":null}"#)?.turn)
    }

    private func event(_ json: String) -> ServerEvent { ServerEvent(line: "data: " + json)! }
    private func message(_ id: Int, _ role: String, _ text: String) -> Message { Message(id: id, bot: "butlern", role: role, text: text) }

    @MainActor func testTurnShowsWorkThenLandsOnce() {
        let chat = ChatModel(demo: true)
        chat.handle(event(#"{"type":"state","bot":"butlern","turn":"dots"}"#))
        XCTAssertTrue(chat.working)
        XCTAssertNil(chat.doing)
        chat.handle(event(#"{"type":"doing","bot":"butlern","text":"Kollar datorn"}"#))
        chat.handle(event(#"{"type":"state","bot":"butlern","turn":"work"}"#))
        XCTAssertEqual(chat.doing, "Kollar datorn")
        let reply = event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Klart"}}"#)
        chat.handle(reply)
        chat.handle(reply)
        XCTAssertFalse(chat.working)
        XCTAssertEqual(chat.rows.count, 1)
        XCTAssertEqual(chat.landing, chat.rows.last?.id)
        chat.handle(event(#"{"type":"state","bot":"butlern","turn":null}"#))
        XCTAssertNotNil(chat.landing, "landningen får inte avbrytas när turen tar slut")
    }

    @MainActor func testAnswerWithoutATurnJustAppears() {
        let chat = ChatModel(demo: true)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Hej"}}"#))
        XCTAssertNil(chat.landing)
        XCTAssertEqual(chat.rows.count, 1)
    }

    @MainActor func testSentBubbleKeepsItsIdentity() {
        let chat = ChatModel(demo: true)
        chat.send("Hej")
        let id = chat.rows[0].id
        XCTAssertEqual(chat.flying, id)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":5,"bot":"butlern","role":"user","text":"Hej"}}"#))
        XCTAssertEqual(chat.rows.map(\.id), [id])
        XCTAssertEqual(chat.rows[0].delivery, .sent)
        chat.merge([message(5, "user", "Hej"), message(6, "assistant", "Hallå")])
        XCTAssertEqual(chat.rows.map(\.message.id), [5, 6])
        XCTAssertEqual(chat.rows[0].id, id)
    }

    @MainActor func testMergeKeepsUnsentAndAdoptsWhatTheServerGot() {
        let chat = ChatModel(demo: true)
        chat.send("Kom fram")
        chat.send("Kom inte fram")
        let ids = chat.rows.map(\.id)
        chat.merge([message(1, "assistant", "Gammalt"), message(2, "user", "Kom fram")])
        XCTAssertEqual(chat.rows.map(\.message.text), ["Gammalt", "Kom fram", "Kom inte fram"])
        XCTAssertEqual(chat.rows.suffix(2).map(\.id), ids)
        XCTAssertEqual(chat.rows.map(\.delivery), [.sent, .sent, .sending])
    }

    @MainActor func testTheSameWordsTwiceAreToldApartByTheirMark() {
        let chat = ChatModel(demo: true)
        chat.send("Ja")
        chat.send("Ja")
        let ids = chat.rows.map(\.id)
        chat.handle(event("{\"type\":\"message\",\"bot\":\"butlern\",\"message\":{\"id\":5,\"bot\":\"butlern\",\"role\":\"user\",\"text\":\"Ja\",\"key\":\"\(ids[1])\"}}"))
        XCTAssertEqual(chat.rows.map(\.id), ids)
        XCTAssertEqual(chat.rows.map(\.delivery), [.sending, .sent])
    }

    func testPicturesInAMessage() {
        let message = event(#"{"type":"message","bot":"butlern","message":{"id":7,"bot":"butlern","role":"assistant","text":"","files":["/api/files/a%20b.png"]}}"#).message!
        XCTAssertEqual(ChatRow(message).photos.map(\.file), ["/api/files/a%20b.png"])
        XCTAssertTrue(ChatRow(Message(id: 1, bot: "butlern", role: "user", text: "Hej")).photos.isEmpty)
    }

    func testRichText() {
        let text = RichText.make("Två helger:\n- **Rom** är billigast\nSe https://www.sas.se.")
        XCTAssertEqual(String(text.characters), "Två helger:\n•  Rom är billigast\nSe https://www.sas.se.")
        XCTAssertEqual(text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }, ["Rom"])
        XCTAssertEqual(text.runs.compactMap(\.link).map(\.absoluteString), ["https://www.sas.se"])
        XCTAssertEqual(RichText.plain("2 ** 3"), "2 ** 3")
        XCTAssertEqual(RichText.spoken("Läs https://www.sas.se nu"), "Läs en länk nu")
        XCTAssertTrue(RichText.make("Skriv till kim@example.com eller ring 08-123 45 67").runs.allSatisfy { $0.link == nil })
    }

    @MainActor func testLettersAreFoundInsideTheText() {
        let letters = Letters(WorkText(text: "Öppnar kalendern"), width: 300, count: Flock.birds)
        XCTAssertEqual(letters.points.count, Flock.birds)
        XCTAssertTrue(letters.points.allSatisfy { $0.x < 200 && $0.y < letters.size.height })
        XCTAssertEqual(letters.size.width, 300)
    }

    func testFlockRhythm() {
        XCTAssertEqual([0, 1, 3, 3.4, 4].map(Flock.phase), [.form, .hold, .hold, .lift, .fly])
        XCTAssertFalse(Flock.shouldWrite(nil, last: nil, flown: 60))
        XCTAssertFalse(Flock.shouldWrite("a", last: nil, flown: 0.5))
        XCTAssertTrue(Flock.shouldWrite("a", last: nil, flown: 1.2))
        XCTAssertFalse(Flock.shouldWrite("a", last: "a", flown: 1.2))
        XCTAssertTrue(Flock.shouldWrite("a", last: "a", flown: 5))
    }

    @MainActor func testOtherChatsDoNotLeakIn() {
        let chat = ChatModel(demo: true)
        chat.handle(event(#"{"type":"message","bot":"trad_1","message":{"id":9,"bot":"trad_1","role":"assistant","text":"Fel chatt"}}"#))
        chat.handle(event(#"{"type":"state","bot":"trad_1","turn":"work"}"#))
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertFalse(chat.working)
    }

    @MainActor func testSwitchingChatsKeepsEachOneApart() {
        let chat = ChatModel(demo: true)
        chat.merge([message(1, "user", "Huvud")])
        chat.menuOpen = true
        chat.go(nil)
        XCTAssertNil(chat.open)
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertFalse(chat.menuOpen)
        chat.brain = .claude
        chat.go("trad_1")
        XCTAssertTrue(chat.rows.isEmpty)
        chat.go(Server.main)
        XCTAssertEqual(chat.rows.map(\.message.text), ["Huvud"])
        chat.go(nil)
        XCTAssertEqual(chat.brain, .auto, "en ny chatt börjar alltid på Auto")
    }

    @MainActor func testMergeKeepsWhatArrivedDuringTheFetch() {
        let chat = ChatModel(demo: true)
        chat.merge([message(1, "user", "Hej")])
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":2,"bot":"butlern","role":"assistant","text":"Nytt"}}"#))
        chat.merge([message(1, "user", "Hej")])
        XCTAssertEqual(chat.rows.map(\.message.id), [1, 2])
    }

    @MainActor func testReactionsToggleAndFollowTheServer() {
        let chat = ChatModel(demo: true)
        chat.merge([message(1, "assistant", "Hej")])
        chat.react("👍", to: chat.rows[0])
        XCTAssertEqual(chat.rows[0].message.reaction, "👍")
        chat.react("👍", to: chat.rows[0])
        XCTAssertNil(chat.rows[0].message.reaction)
        chat.handle(event(#"{"type":"reaction","bot":"butlern","id":1,"reaction":"❤️"}"#))
        XCTAssertEqual(chat.rows[0].message.reaction, "❤️")
        chat.handle(event(#"{"type":"reaction","bot":"butlern","id":1,"reaction":null}"#))
        XCTAssertNil(chat.rows[0].message.reaction)
    }

    @MainActor func testDeletingTheOpenThreadGoesHome() throws {
        let json = #"{"id":"trad_1","title":"Rom","model":"gpt","created":1,"updated":1,"unread":0,"turn":null,"last":""}"#
        let thread = try JSONDecoder().decode(ChatThread.self, from: Data(json.utf8))
        let chat = ChatModel(demo: true)
        chat.go(thread.id)
        chat.delete(thread)
        XCTAssertEqual(chat.open, Server.main)
    }

    func testMenuSections() {
        func thread(_ id: String, _ daysAgo: Double) -> ChatThread {
            ChatThread(id: id, title: id, model: "auto", updated: Date.now.addingTimeInterval(-daysAgo * 86_400).timeIntervalSince1970 * 1000, unread: 0, turn: nil, doing: nil)
        }
        let sections = SideMenu.sections([thread("a", 0), thread("b", 1), thread("c", 9)])
        XCTAssertEqual(sections.map(\.name), ["Idag", "Igår", "Tidigare"])
        XCTAssertEqual(sections.map { $0.threads.map(\.id) }, [["a"], ["b"], ["c"]])
        XCTAssertTrue(SideMenu.sections([]).isEmpty)
    }

    func testTranscriptFollowsRevisionsAndPauses() {
        var heard = Transcript()
        heard.hear("När slutar", closes: false)
        heard.hear("När slutar jag", closes: true)
        // Efter en paus börjar igenkänningen ibland om från noll …
        heard.hear("och hinner", closes: false)
        XCTAssertEqual(heard.words, ["När", "slutar", "jag", "och", "hinner"])
        // … och ibland fortsätter den med hela texten.
        heard.hear("När slutar jag, och hinner jag träna?", closes: true)
        XCTAssertEqual(heard.words, ["När", "slutar", "jag,", "och", "hinner", "jag", "träna?"])
        heard.hear("", closes: true)
        XCTAssertEqual(heard.words.count, 7)
    }

    func testLoudnessAdaptsToTheRoom() {
        for (quiet, voice) in [(Float(0.0005), Float(0.02)), (0.005, 0.15)] {
            var loudness = Loudness()
            for _ in 0..<400 { _ = loudness.level(rms: quiet) }
            XCTAssertLessThan(loudness.level(rms: quiet), 0.15)
            XCTAssertGreaterThan(loudness.level(rms: voice), 0.7)
        }
    }

    @MainActor func testSpokenWordsWrapAndKeepTheirTime() {
        let flock = VoiceFlock()
        flock.start(from: .zero)
        flock.hear(["När", "slutar"], width: 402)
        let first = flock.words[0]
        flock.hear("När slutade jag igår och hinner jag till gymmet".split(separator: " ").map(String.init), width: 402)
        XCTAssertEqual(flock.words.count, 9)
        XCTAssertEqual(flock.words[0].at, first.at)
        XCTAssertEqual(flock.words[1].text, "slutade")
        XCTAssertFalse(flock.words[1].points.isEmpty)
        XCTAssertGreaterThan(flock.words.last!.place.y, 0)
        XCTAssertLessThanOrEqual(flock.block(in: CGSize(width: 402, height: 874)).maxX, 402 - 27)
        flock.hear(["När"], width: 402)
        XCTAssertEqual(flock.words.count, 1)
    }

    func testAnswerIsRevealedBehindThePen() {
        XCTAssertEqual(Written.shown(1, pen: 1, speed: 2), 0)
        XCTAssertEqual(Written.shown(1, pen: 1 + 2 * Flock.settle, speed: 2), 1, accuracy: 0.001)
        XCTAssertEqual(Flock.writing(lines: 1), 0.8)
        XCTAssertEqual(Flock.writing(lines: 80), 3.2)
    }

    private let mailCard = #"{"id":4,"kind":"mejl","title":"Mejl till Kim","text":"","state":"väntar","mail":{"to":"kim@example.com","subject":"Hej","body":"Lördag"}}"#

    @MainActor func testCardsFollowTheServer() {
        let chat = ChatModel(demo: true)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Så här","cards":["# + mailCard + "]}}"))
        XCTAssertEqual(chat.rows[0].message.cards?.first?.mail?.to, "kim@example.com")
        chat.go("trad_1")
        chat.handle(event(#"{"type":"card","card":"# + mailCard.replacingOccurrences(of: "väntar", with: "klar") + "}"))
        chat.go(Server.main)
        XCTAssertEqual(chat.rows[0].message.cards?.first?.state, .done, "kortet ändras även i en chatt som inte syns")
    }

    @MainActor func testAMailIsSentAsMaxSawItAndOnlyOnce() {
        let chat = ChatModel(demo: true)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"","cards":["# + mailCard + "]}}"))
        let card = chat.rows[0].message.cards![0]
        chat.edit(card, to: Mail(to: "kim@example.com", subject: "Hej", body: "Söndag"))
        XCTAssertEqual(chat.mail(on: card)?.body, "Söndag")
        chat.answer(card, yes: true)
        let sent = chat.rows[0].message.cards![0]
        XCTAssertEqual(sent.state, .done)
        XCTAssertEqual(sent.mail?.body, "Söndag")
        chat.answer(sent, yes: false)
        XCTAssertEqual(chat.rows[0].message.cards![0].state, .done)
    }

    @MainActor func testEachCompanyHasItsModels() {
        XCTAssertEqual(Brain.allCases.map { $0.models.map(\.name) }, [[], ["Sonnet 5.5", "Opus 5.5"], ["6.1 Terra", "6.2 Sol", "6.3 Astra"], ["Hydrogen", "Neon", "Carbon"]])
        let chat = ChatModel(demo: true)
        chat.brain = .gemini
        XCTAssertEqual(chat.model?.id, "gemini-4-hydrogen")
        chat.model = chat.brain.models[2]
        chat.brain = .claude
        XCTAssertEqual(chat.model?.id, "claude-sonnet-5-5")
        chat.brain = .gpt
        XCTAssertEqual(chat.model?.id, "gpt-6.3-astra", "ett företag ska aldrig ge en svagare modell än förut")
        chat.brain = .auto
        XCTAssertNil(chat.model)
    }

    func testRoutineFromTheServer() throws {
        let json = #"{"id":"schema_a","kind":"schema","text":"Matlåda","when":"Mån–tors 15:30","next":1797172200000,"time":"15:30","days":[1,2,3,4],"editable":true,"removable":true}"#
        let routine = try JSONDecoder().decode(Routine.self, from: Data(json.utf8))
        XCTAssertEqual(routine.timing(), "Mån–tors 15:30")
        XCTAssertEqual(Routine.clock(Routine.date("15:30")!), "15:30")
        XCTAssertTrue(routine.edits(text: "Matlåda", time: "15:30", days: [1, 2, 3, 4], once: .now).isEmpty, "inget ändrat, inget skickas")
        let edits = routine.edits(text: "Middag", time: "16:00", days: [5], once: .now)
        XCTAssertEqual(edits["text"] as? String, "Middag")
        XCTAssertEqual(edits["time"] as? String, "16:00")
        XCTAssertEqual(edits["days"] as? [Int], [5])
        XCTAssertNil(edits["once"])
    }

    func testOnceInWords() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 20))!
        func words(_ day: Int, _ hour: Int) -> String {
            let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: 5))!
            return Routine(id: "a", kind: "schema", text: "", when: "En gång", once: date.timeIntervalSince1970 * 1000, editable: true, removable: true).timing(now: now, calendar: calendar)
        }
        XCTAssertEqual(words(13, 22), "Idag 22:05")
        XCTAssertEqual(words(14, 7), "Imorgon 07:05")
        XCTAssertEqual(words(18, 7), "Fredag 18 december 07:05")
    }

    @MainActor func testIslandLinkOpensTheRightChat() {
        let chat = ChatModel(demo: true)
        chat.follow(ButlernActivity(chat: "trad_1", since: .now).link!)
        XCTAssertEqual(chat.open, "trad_1")
        chat.follow(URL(string: "https://exempel.se/chat/trad_2")!)
        XCTAssertEqual(chat.open, "trad_1")
    }

    func testOngoingSnapshotDecodesAndFormatsTimes() throws {
        let json = """
        {
          "jobs": [{"id": 7, "title": "Bygg sida", "kind": "kod", "status": "pågår", "stateText": "Jobbar", "detail": "Claude", "startedAt": 1797172200000}],
          "watches": [{"id": "bevakning_1", "kind": "egen", "title": "Skärm", "detail": "Senast 1790 kr.", "running": false, "lastRun": 1797170000000, "nextRun": 1797180000000}],
          "recent": [{"id": 6, "title": "Kolla priser", "kind": "research", "status": "misslyckad", "stateText": "Misslyckades", "detail": "Timeout", "startedAt": 1797160000000, "finishedAt": 1797161000000}]
        }
        """
        let snap = try JSONDecoder().decode(OngoingSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snap.jobs.first?.title, "Bygg sida")
        XCTAssertEqual(snap.watches.first?.id, "bevakning_1")
        XCTAssertEqual(snap.recent.first?.status, "misslyckad")
        XCTAssertEqual(ServerEvent(line: #"data: {"type":"ongoing"}"#)?.type, "ongoing")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 15, minute: 30))!
        let nowMs = now.timeIntervalSince1970 * 1000
        XCTAssertEqual(OngoingTime.elapsed(since: nowMs - 20_000, now: now), "Just nu")
        XCTAssertEqual(OngoingTime.elapsed(since: nowMs - 4 * 60_000, now: now), "4 min")
        XCTAssertEqual(OngoingTime.elapsed(since: nowMs - 60 * 60_000, now: now), "1 tim")
        XCTAssertEqual(OngoingTime.elapsed(since: nowMs - 135 * 60_000, now: now), "2 tim 15 min")

        func dateMs(_ day: Int, _ hour: Int, _ minute: Int) -> Double {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!.timeIntervalSince1970 * 1000
        }
        XCTAssertEqual(OngoingTime.when(dateMs(13, 14, 20), now: now, calendar: calendar), "Idag 14:20")
        XCTAssertEqual(OngoingTime.when(dateMs(12, 21, 5), now: now, calendar: calendar), "Igår 21:05")
        XCTAssertEqual(OngoingTime.when(dateMs(14, 7, 30), now: now, calendar: calendar), "Imorgon 07:30")
    }

    @MainActor func testOngoingListStopsDemoJobAndSwitchingChatsLeavesOngoing() async {
        let chat = ChatModel(demo: true)
        await chat.ongoing.load(from: nil)
        let first = try! XCTUnwrap(chat.ongoing.snapshot?.jobs.first)
        XCTAssertGreaterThanOrEqual(chat.ongoing.snapshot?.watches.count ?? 0, 2)
        XCTAssertEqual(chat.ongoing.snapshot?.cards?.first?.state, .waiting)
        await chat.ongoing.stop(first, at: nil)
        XCTAssertFalse(chat.ongoing.snapshot?.jobs.contains { $0.id == first.id } ?? true)
        XCTAssertEqual(chat.ongoing.snapshot?.recent.first?.id, first.id)
        XCTAssertEqual(chat.ongoing.snapshot?.recent.first?.status, "stoppad")

        // Svara på ett väntande kort i Pågår -> uppdateras direkt
        let card = try! XCTUnwrap(chat.ongoing.snapshot?.cards?.first)
        chat.answer(card, yes: true)
        XCTAssertEqual(chat.ongoing.snapshot?.cards?.first?.state, .done)

        // Kör om ett avslutat jobb -> dyker upp i pågående jobb
        let finished = try! XCTUnwrap(chat.ongoing.snapshot?.recent.first)
        let error = await chat.ongoing.retry(finished, at: nil)
        XCTAssertNil(error)
        XCTAssertEqual(chat.ongoing.snapshot?.jobs.first?.title, finished.title)

        chat.screen = .ongoing
        chat.go(Server.main)
        XCTAssertEqual(chat.screen, .chat)
    }

    @MainActor func testScreenSwipeSwitchesBetweenChatAndOngoing() {
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -80, speed: 0), .ongoing)
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -20, speed: -500), .ongoing)
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -20, speed: -100), .chat)
        XCTAssertEqual(ScreenPan.target(from: .ongoing, moved: 80, speed: 0), .chat)
        XCTAssertEqual(ScreenPan.target(from: .ongoing, moved: 20, speed: 500), .chat)
        XCTAssertEqual(ScreenPan.target(from: .ongoing, moved: 20, speed: 100), .ongoing)
    }

    func testRichTextBlocksAndWebLinks() {
        let plain = "Bara vanlig text."
        XCTAssertEqual(RichText.blocks(plain), [.text(plain)])

        let withCode = """
        Här är koden:
        ```swift
        let x = 1
        ```
        Se https://www.sas.se och https://www.sas.se samt https://github.com/apple/swift.
        """
        let blocks = RichText.blocks(withCode)
        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(blocks[0], .text("Här är koden:"))
        XCTAssertEqual(blocks[1], .code(language: "swift", body: "let x = 1"))
        XCTAssertEqual(blocks[2], .text("Se https://www.sas.se och https://www.sas.se samt https://github.com/apple/swift."))

        let links = RichText.webLinks(withCode)
        XCTAssertEqual(links.map(\.label), ["sas.se", "github.com/apple/swift"])
        XCTAssertTrue(RichText.webLinks("Skriv till kim@example.com").isEmpty)
    }
}
