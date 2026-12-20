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
        chat.go(Server.main)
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

    @MainActor func testAnswerWhileInCodeNeedsNoDelayedAnimation() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
        chat.screen = .code
        chat.handle(event(#"{"type":"state","bot":"butlern","turn":"dots"}"#))
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Klart"}}"#))
        XCTAssertEqual(chat.rows.last?.message.text, "Klart")
        XCTAssertFalse(chat.working)
        XCTAssertNil(chat.landing)
    }

    @MainActor func testAnswerWithoutATurnJustAppears() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Hej"}}"#))
        XCTAssertNil(chat.landing)
        XCTAssertEqual(chat.rows.count, 1)
    }

    @MainActor func testSentBubbleKeepsItsIdentity() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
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
        chat.go(Server.main)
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
        chat.go(Server.main)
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
        chat.go(Server.main)
        chat.handle(event(#"{"type":"message","bot":"trad_1","message":{"id":9,"bot":"trad_1","role":"assistant","text":"Fel chatt"}}"#))
        chat.handle(event(#"{"type":"state","bot":"trad_1","turn":"work"}"#))
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertFalse(chat.working)
    }

    @MainActor func testSwitchingChatsKeepsEachOneApart() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
        chat.merge([message(1, "user", "Huvud")])
        chat.menuOpen = true
        chat.go(nil)
        XCTAssertNil(chat.open)
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertFalse(chat.menuOpen)
        chat.choose(.storm)
        chat.go("trad_1")
        XCTAssertTrue(chat.rows.isEmpty)
        chat.go(Server.main)
        XCTAssertEqual(chat.rows.map(\.message.text), ["Huvud"])
        chat.go(nil)
        XCTAssertEqual(chat.level, .storm, "en ny chatt får nivån som valdes senast")
    }

    @MainActor func testMergeKeepsWhatArrivedDuringTheFetch() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
        chat.merge([message(1, "user", "Hej")])
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":2,"bot":"butlern","role":"assistant","text":"Nytt"}}"#))
        chat.merge([message(1, "user", "Hej")])
        XCTAssertEqual(chat.rows.map(\.message.id), [1, 2])
    }

    @MainActor func testReactionsToggleAndFollowTheServer() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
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
        XCTAssertNil(chat.open)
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

    @MainActor func testVoiceKeepsLongWordsInsideTheScreenAndReleasesOldPoints() {
        let flock = VoiceFlock()
        flock.start(from: .zero)
        let term = "Användargränssnittsförbättringar"
        flock.hear([term], width: 320)
        XCTAssertGreaterThan(flock.words.count, 1)
        XCTAssertEqual(flock.words.map(\.text).joined(), term)
        XCTAssertLessThanOrEqual(flock.block(in: CGSize(width: 320, height: 640)).maxX, 320 - VoiceFlock.margin)
        flock.hear([term], width: 1024)
        XCTAssertEqual(flock.words.count, 1)
        flock.hear(Array(repeating: "Hej", count: 100), width: 375)
        XCTAssertTrue(flock.words[0].points.isEmpty)
        XCTAssertFalse(flock.words[99].points.isEmpty)
        flock.hear([], width: 375)
        XCTAssertTrue(flock.words.isEmpty)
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
        chat.go(Server.main)
        chat.handle(event(#"{"type":"message","bot":"butlern","message":{"id":9,"bot":"butlern","role":"assistant","text":"Så här","cards":["# + mailCard + "]}}"))
        XCTAssertEqual(chat.rows[0].message.cards?.first?.mail?.to, "kim@example.com")
        chat.go("trad_1")
        chat.handle(event(#"{"type":"card","card":"# + mailCard.replacingOccurrences(of: "väntar", with: "klar") + "}"))
        chat.go(Server.main)
        XCTAssertEqual(chat.rows[0].message.cards?.first?.state, .done, "kortet ändras även i en chatt som inte syns")
    }

    @MainActor func testAMailIsSentAsMaxSawItAndOnlyOnce() {
        let chat = ChatModel(demo: true)
        chat.go(Server.main)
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
    }

    @MainActor func testLevelFollowsTheOpenChat() throws {
        XCTAssertEqual(ChatLevel.allCases.map(\.name), ["Bris", "Vind", "Storm"])
        let json = #"[{"id":"trad_1","title":"Rom","model":"gpt-6.2-sol","level":"vind","updated":1,"unread":0,"turn":null},{"id":"trad_2","title":"Prov","model":"auto","updated":1,"unread":0,"turn":null}]"#
        let threads = try JSONDecoder().decode([ChatThread].self, from: Data(json.utf8))
        XCTAssertEqual(threads.map(\.level), [.vind, nil], "en äldre server saknar nivå")
        let chat = ChatModel(demo: true)
        XCTAssertEqual(chat.level, .vind, "första gången är det Vind")
        chat.choose(.bris)
        XCTAssertEqual(chat.level, .bris)
        chat.go("trad_9")
        XCTAssertNil(chat.level, "okänd nivå visas inte som något annat")
    }

    func testRepliesAreOptional() throws {
        let with = try JSONDecoder().decode(Message.self, from: Data(#"{"id":1,"bot":"gry","role":"assistant","text":"Ska jag?","replies":["Ja","Nej"]}"#.utf8))
        XCTAssertEqual(with.replies, ["Ja", "Nej"])
        XCTAssertNil(try JSONDecoder().decode(Message.self, from: Data(#"{"id":1,"bot":"gry","role":"assistant","text":"Hej"}"#.utf8)).replies)
    }

    func testRoutineOnlyShowsTheScheduleLevelWhenItChoosesTheModel() {
        let owner = BotProfile(id: "a", name: "Vera", shape: "cloud", persona: "", level: .bris, scheduleLevel: .storm)
        var routine = Routine(id: "r", kind: "schema", text: "Nyheter", when: "Varje morgon",
                              model: "auto", botName: "Vera", lastModel: "gemini-4-neon", bot: "a", editable: true, removable: true)
        XCTAssertEqual(routine.modelLine(for: owner), "Vera · Storm")
        XCTAssertEqual(routine.modelLine(for: nil), "Vera · Auto")
        XCTAssertEqual(routine.lastRun, "Senast körde Gemini Neon")
        routine.model = "claude-sonnet-5-5"
        XCTAssertEqual(routine.modelLine(for: owner), "Vera · Claude Sonnet 5.5")
    }

    func testBotLimitsAgreeWithServerEvenWithEmoji() {
        var draft = BotDraft()
        draft.name = String(repeating: "🌊", count: 15)
        draft.persona = "Hjälper till med vädret."
        XCTAssertTrue(draft.valid)
        draft.name += "a"
        XCTAssertFalse(draft.valid)
        XCTAssertNotNil(draft.validationNote)
        draft.name = "Vera"
        draft.persona = String(repeating: "🌊", count: 751)
        XCTAssertFalse(draft.valid)
        XCTAssertNotNil(draft.validationNote)
    }

    func testRoutineKeepsItsFirstChoiceWhenAnotherModelStepsIn() throws {
        let json = #"{"id":"schema_a","kind":"schema","text":"Tåget","when":"Vardagar 07:10","model":"gemini-4-neon","lastModel":"gpt-6.3-astra","usedBackup":true,"editable":true,"removable":true}"#
        var routine = try JSONDecoder().decode(Routine.self, from: Data(json.utf8))
        XCTAssertEqual(routine.modelName, "Gemini Neon")
        XCTAssertEqual(routine.lastRun, "Reserv senast · ChatGPT 6.3 Astra")
        routine.usedBackup = false
        routine.lastModel = routine.model
        XCTAssertNil(routine.lastRun)
        routine.model = "auto"
        XCTAssertEqual(routine.modelName, "Auto")
        XCTAssertEqual(routine.lastRun, "Senast körde Gemini Neon")
        XCTAssertEqual(Brain.displayName("claude"), "Claude")
    }

    @MainActor
    func testRoutineEventRefreshesOnlyTheList() {
        let chat = ChatModel(demo: true)
        let before = chat.routineVersion
        chat.handle(event(#"{"type":"routines"}"#))
        XCTAssertEqual(chat.routineVersion, before + 1)
        XCTAssertFalse(chat.menuOpen)
        XCTAssertFalse(chat.working)
    }

    func testRoutineFromTheServer() throws {
        let json = #"{"id":"schema_a","kind":"schema","text":"Matlåda","when":"Mån–tors 15:30","next":1797172200000,"time":"15:30","days":[1,2,3,4],"editable":true,"removable":true}"#
        let routine = try JSONDecoder().decode(Routine.self, from: Data(json.utf8))
        XCTAssertEqual(routine.timing(), "Mån–tors 15:30")
        XCTAssertNil(routine.modelName)
        XCTAssertNil(routine.lastRun)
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

        chat.showOngoing = true
        chat.screen = .code
        chat.go(Server.main)
        XCTAssertFalse(chat.showOngoing)
        XCTAssertEqual(chat.screen, .chat)
    }

    @MainActor func testScreenSwipeSwitchesBetweenChatAndCode() {
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -80, speed: 0), .code)
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -20, speed: -500), .code)
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: -20, speed: -100), .chat)
        XCTAssertEqual(ScreenPan.target(from: .code, moved: 80, speed: 0), .chat)
        XCTAssertEqual(ScreenPan.target(from: .code, moved: 20, speed: 500), .chat)
        XCTAssertEqual(ScreenPan.target(from: .code, moved: 20, speed: 100), .code)
    }

    func testNewestMeansCloseToTheEnd() {
        XCTAssertTrue(Reading(length: 2_000, distance: 40, height: 800).newest)
        XCTAssertFalse(Reading(length: 2_000, distance: 100, height: 800).newest)
    }

    func testPauseBetweenWordsAndNoisyRoom() {
        var turn = TurnSilence()
        XCTAssertFalse(turn.ready("", level: 0, at: 15))
        XCTAssertFalse(turn.ready("Kan", level: 0.8, at: 16))
        XCTAssertFalse(turn.ready("Kan", level: 0, at: 17))
        XCTAssertFalse(turn.ready("Kan du", level: 0, at: 17.1))
        XCTAssertFalse(turn.ready("Kan du", level: 0.6, at: 18.5))
        XCTAssertTrue(turn.ready("Kan du", level: 0, at: 19.5))
        XCTAssertTrue(turn.ready("Kan du", level: 0.9, at: 21))
    }

    func testCallReplyWithAndWithoutAudio() throws {
        let decoder = JSONDecoder()
        let normal = try decoder.decode(CallReply.self, from: Data(#"{"text":"Hej","audio":"AQI="}"#.utf8))
        XCTAssertEqual(normal.audio, Data([1, 2]))
        let fallback = try decoder.decode(CallReply.self, from: Data(#"{"text":"Hej"}"#.utf8))
        XCTAssertNil(fallback.audio)
    }

    func testCallStreamLinesParseDoingPartialReplyAndIgnoreUnknown() throws {
        XCTAssertEqual(try Server.parseCallLine(#"{"doing":"Öppnar kalendern"}"#), .doing("Öppnar kalendern"))
        XCTAssertEqual(try Server.parseCallLine(#"{"partial":"Hej Max"}"#), .partial("Hej Max"))
        XCTAssertEqual(try Server.parseCallLine(#"{"text":"Hej Max!"}"#), .reply(CallReply(text: "Hej Max!", audio: nil)))
        XCTAssertEqual(try Server.parseCallLine(#"{"error":"Försök igen."}"#), .error("Försök igen."))
        XCTAssertEqual(try Server.parseCallLine(#"{"future":"okänd"}"#), .ignore)
        XCTAssertEqual(try Server.parseCallLine("inte json"), .ignore)
    }

    @MainActor func testCallStatusAndFlockModesFollowState() {
        XCTAssertEqual(VoiceView.statusText(state: .connecting, doing: nil, hasLiveAnswer: false, note: nil), "Gör dig redo")
        XCTAssertEqual(VoiceView.statusText(state: .listening, doing: nil, hasLiveAnswer: false, note: nil), "Lyssnar")
        XCTAssertEqual(VoiceView.statusText(state: .thinking, doing: nil, hasLiveAnswer: false, note: nil), "Tänker")
        XCTAssertEqual(VoiceView.statusText(state: .thinking, doing: "Öppnar kalendern", hasLiveAnswer: false, note: nil), "Öppnar kalendern…")
        XCTAssertEqual(VoiceView.statusText(state: .thinking, doing: "Öppnar kalendern", hasLiveAnswer: true, note: nil), "Svarar")
        XCTAssertEqual(VoiceView.statusText(state: .paused, doing: nil, hasLiveAnswer: false, note: "Avbrutet"), "Avbrutet")
        XCTAssertEqual(VoiceView.statusText(state: .paused, doing: nil, hasLiveAnswer: false, note: nil), "Pausat")

        XCTAssertEqual(VoiceFlock.mode(inCall: false, state: .listening, hasLiveAnswer: false), .dictation)
        XCTAssertEqual(VoiceFlock.mode(inCall: true, state: .listening, hasLiveAnswer: false), .listening)
        XCTAssertEqual(VoiceFlock.mode(inCall: true, state: .thinking, hasLiveAnswer: false), .thinking)
        XCTAssertEqual(VoiceFlock.mode(inCall: true, state: .thinking, hasLiveAnswer: true), .answering)
        XCTAssertEqual(VoiceFlock.mode(inCall: true, state: .paused, hasLiveAnswer: false), .paused)
    }

    func testCodeTeamPreventsDuplicatesAndLimitsHelpers() {
        var team = CodeTeam(title: " Projekt ")
        team.toggle(team.lead)
        XCTAssertTrue(team.helpers.isEmpty)
        team.toggle("gemini-4-neon")
        team.toggle("claude-sonnet-5-5")
        team.toggle("gemini-4-carbon")
        XCTAssertEqual(team.helpers, ["gemini-4-neon", "claude-sonnet-5-5"])
        team.choose("gemini-4-neon")
        XCTAssertEqual(team.helpers, ["claude-sonnet-5-5"])
        XCTAssertEqual(team.clean, "Projekt")
        XCTAssertTrue(team.valid)
        XCTAssertEqual(Brain.displayName(team.lead), "Gemini Neon")
        XCTAssertEqual(Set(CodeTeam.models.map(\.id)).count, CodeTeam.models.count)
    }

    func testCodeFile() {
        XCTAssertTrue(CodeFile.allowed("Stöd/Min vy.swift"))
        for path in ["", "../del", "a/.git/config", "/del", "x//fil", "a.pem", "a\\b"] {
            XCTAssertFalse(CodeFile.allowed(path))
        }
        XCTAssertFalse(CodeFile(path: "a", text: String(repeating: "a", count: 200_001)).valid)
        XCTAssertEqual(ServerEvent(line: #"data: {"type":"code"}"#)?.type, "code")
    }

    func testCodeSummaryAndResponseWithNoMode() throws {
        let line = #"{"id":"a","title":"Test","lead":"gemini-4-neon","helpers":[],"revision":3,"updated":4,"stage":"ready","count":1}"#
        let summary = try JSONDecoder().decode(CodeProject.self, from: Data(line.utf8))
        XCTAssertFalse(summary.running)
        XCTAssertNil(summary.files)
        let answer = #"{"lead":"gemini-4-neon","prompt":"En fråga","answer":"Ett svar","advice":[]}"#
        let turn = try JSONDecoder().decode(CodeTurn.self, from: Data(answer.utf8))
        XCTAssertEqual(turn.answer, "Ett svar")
        XCTAssertEqual(CodeTeam.short(summary.lead), "Neon")
    }

    func testCodePreviewDoesNotDependOnChatMessages() throws {
        let line = #"{"lead":"gemini-4-neon","prompt":"Visa förslaget","answer":"Så här.","advice":[],"preview":{"file":"/api/files/code/abc.jpg","sketch":true,"mobile":true}}"#
        let turn = try JSONDecoder().decode(CodeTurn.self, from: Data(line.utf8))
        XCTAssertEqual(turn.preview?.file, "/api/files/code/abc.jpg")
        XCTAssertEqual(turn.preview?.sketch, true)
        XCTAssertEqual(turn.preview?.mobile, true)
        XCTAssertEqual(turn.answer, "Så här.")
    }

    @MainActor func testCodeScrollRespectsWhatImReadingEvenAtHistoryLimit() async throws {
        let code = CodeWorkspace()
        await code.load(from: nil)
        var item = try XCTUnwrap(code.projects?.first)
        let start = CodeReading(item)
        item.stage = .writing
        item.history = Array(repeating: CodeTurn(prompt: "Fråga", answer: ""), count: 20)
        let busy = CodeReading(item)
        XCTAssertEqual(busy.target(after: start, newest: false), .end)
        XCTAssertNil(busy.target(after: nil, newest: true))
        item.stage = .ready
        item.history?[19] = CodeTurn(prompt: "Fråga", answer: "Långt svar")
        let done = CodeReading(item)
        XCTAssertEqual(done.target(after: busy, newest: true), .answer(19))
        XCTAssertNil(done.target(after: busy, newest: false))
        XCTAssertNil(done.target(after: done, newest: true))
        XCTAssertNil(item.summary.history)
        XCTAssertNil(item.summary.files)
        XCTAssertEqual(item.summary.count, item.count)
    }

    @MainActor func testCodeCannotChangeTheWrongProjectAfterSwitching() async throws {
        let code = CodeWorkspace()
        await code.load(from: nil)
        let first = try XCTUnwrap(code.projects?.first)
        await code.open(first, at: nil)
        code.setDraft("Ett", for: first.id)
        code.back()
        let team = CodeTeam(title: "Andra projektet")
        let created = await code.save("settings", project: nil, fields: ["id": "andra", "team": team.body], at: nil)
        XCTAssertTrue(created)
        code.setDraft("Två", for: "andra")
        code.setDraft("Sen ändring", for: first.id)
        await code.run(in: first.id, at: nil)
        let deleted = await code.save("delete", project: first, at: nil)
        XCTAssertFalse(deleted)
        XCTAssertEqual(code.selected?.title, team.title)
        XCTAssertEqual(code.selected?.history?.count, 0)
        XCTAssertEqual(code.draft, "Två")
        code.back()
        await code.open(first, at: nil)
        XCTAssertEqual(code.draft, "Ett")
        await code.run(in: first.id, at: nil)
        let changed = await code.save("delete", project: first, at: nil)
        XCTAssertFalse(changed)
        XCTAssertEqual(code.projects?.count, 2)
    }

    @MainActor func testProjectDraftAndAutomaticSaveWithUndo() async throws {
        let code = CodeWorkspace()
        await code.load(from: nil)
        let item = try XCTUnwrap(code.projects?.first)
        await code.open(item, at: nil)
        code.dictate("En ny hälsning", to: item.id)
        code.dictate("Annan uppgift", to: "b")
        code.back()
        await code.open(item, at: nil)
        XCTAssertEqual(code.draft, "En ny hälsning")
        await code.run(in: item.id, at: nil)
        let changed = try XCTUnwrap(code.selected)
        XCTAssertFalse(changed.running)
        XCTAssertEqual(changed.canUndo, true)
        XCTAssertNotEqual(changed.files, item.files)
        XCTAssertEqual(changed.history?.last?.outcome, "saved")
        code.draft = "Kan du korta ner den lite till?"
        await code.run(in: item.id, at: nil)
        let revised = try XCTUnwrap(code.selected)
        XCTAssertEqual(revised.history?.count, 2)
        XCTAssertNotEqual(revised.files, changed.files)
        XCTAssertEqual(code.draft, "")
        await code.save("undo", project: revised, at: nil)
        XCTAssertEqual(code.selected?.files, changed.files)
        XCTAssertEqual(code.selected?.history?.last?.outcome, "undone")
        XCTAssertEqual(code.selected?.canUndo, false)
        code.clear()
        XCTAssertNil(code.selected)
        XCTAssertNil(code.projects)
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

    @MainActor func testBotScheduleLevelStaysIndependentFromChatLevel() async throws {
        let fallback = BotProfile(id: "a", name: "A", shape: "cloud", persona: "Håller koll på läget.", level: .storm)
        XCTAssertEqual(fallback.effectiveScheduleLevel, .storm)

        let split = BotProfile(id: "b", name: "Projekten", shape: "lighthouse", persona: "Håller koll på projekten.", level: .bris, scheduleLevel: .storm)
        XCTAssertEqual(split.effectiveScheduleLevel, .storm)
        let draft = BotDraft(bot: split, backdrop: .sky)
        XCTAssertEqual(draft.level, .bris)
        XCTAssertEqual(draft.scheduleLevel, .storm)
        let body = draft.body()
        XCTAssertEqual(body["level"] as? String, "bris")
        XCTAssertEqual(body["scheduleLevel"] as? String, "storm")

        let chat = ChatModel(demo: true)
        let saveErr = await chat.saveBot(draft, existing: nil)
        XCTAssertNil(saveErr)
        let botId = try XCTUnwrap(chat.bots.first?.id)
        let err = await chat.setScheduleLevel(.vind, for: botId)
        XCTAssertNil(err)
        XCTAssertEqual(chat.bots.first?.level, .bris)
        XCTAssertEqual(chat.bots.first?.effectiveScheduleLevel, .vind)
        chat.choose(.storm)
        XCTAssertEqual(chat.bots.first?.level, .storm)
        XCTAssertEqual(chat.bots.first?.effectiveScheduleLevel, .vind)
    }

    @MainActor func testOrkanPullProgressAndThreshold() {
        XCTAssertEqual(LevelRow.orkanPullProgress(translation: CGSize(width: 5, height: 0)), 0)
        XCTAssertEqual(LevelRow.orkanPullProgress(translation: CGSize(width: -40, height: 0)), 0)
        XCTAssertEqual(LevelRow.orkanPullProgress(translation: CGSize(width: 24, height: 50)), 0)
        XCTAssertEqual(LevelRow.orkanPullProgress(translation: CGSize(width: 44, height: 0)), 0.5, accuracy: 0.01)
        XCTAssertEqual(LevelRow.orkanPullProgress(translation: CGSize(width: 90, height: 0)), 1.0, accuracy: 0.001)

        XCTAssertFalse(LevelRow.orkanShouldTrigger(translation: CGSize(width: 30, height: 0), predicted: CGSize(width: 35, height: 0)))
        XCTAssertTrue(LevelRow.orkanShouldTrigger(translation: CGSize(width: 72, height: 0), predicted: CGSize(width: 75, height: 0)))
        XCTAssertTrue(LevelRow.orkanShouldTrigger(translation: CGSize(width: 42, height: 0), predicted: CGSize(width: 110, height: 0)))

        XCTAssertEqual(LevelRow.orkanStage(for: 0.1), 0)
        XCTAssertEqual(LevelRow.orkanStage(for: 0.3), 1)
        XCTAssertEqual(LevelRow.orkanStage(for: 0.55), 2)
        XCTAssertEqual(LevelRow.orkanStage(for: 0.78), 3)
        XCTAssertEqual(LevelRow.orkanStage(for: 0.95), 4)
    }

    func testProjectInstructionIsOptionalAndKeepsSwedishText() throws {
        let older = #"{"id":2,"title":"Tillåt","text":"Fortsätt?","state":"väntar"}"#
        let proposal = #"{"id":3,"title":"Kvällsläge","text":"Dagskvoten är okänd.","state":"väntar","instruction":"Jämför två sätt att förbättra läsbarheten."}"#
        let decode = JSONDecoder()
        XCTAssertNil(try decode.decode(Card.self, from: Data(older.utf8)).instruction)
        let card = try decode.decode(Card.self, from: Data(proposal.utf8))
        XCTAssertEqual(card.instruction, "Jämför två sätt att förbättra läsbarheten.")
        XCTAssertEqual(card.text, "Dagskvoten är okänd.")
    }

    func testCallBodyMarksWatch() {
        let body = Server.callBody(
            text: "Hej",
            history: [],
            localVoice: false,
            voice: "mattias",
            display: nil,
            source: "klocka",
            asked: "Hur är min puls?",
            id: "klocka-0001"
        )
        XCTAssertEqual(body["source"] as? String, "klocka")
        XCTAssertEqual(body["asked"] as? String, "Hur är min puls?")
        XCTAssertEqual(body["id"] as? String, "klocka-0001")
    }

    func testCallBodyWithoutWatchFields() {
        let body = Server.callBody(
            text: "Hej",
            history: [],
            localVoice: false,
            voice: "mattias",
            display: nil,
            source: nil,
            asked: nil,
            id: nil
        )
        XCTAssertNil(body["source"])
        XCTAssertNil(body["asked"])
        XCTAssertNil(body["id"])
    }

    func testMessageDecodesSource() throws {
        let decoder = JSONDecoder()
        let with = try decoder.decode(Message.self, from: Data(#"{"id":1,"bot":"butlern","role":"user","text":"Hej","source":"klocka"}"#.utf8))
        XCTAssertEqual(with.source, "klocka")
        let without = try decoder.decode(Message.self, from: Data(#"{"id":1,"bot":"butlern","role":"user","text":"Hej"}"#.utf8))
        XCTAssertNil(without.source)
    }

    func testWatchNoticesDecode() throws {
        let json = #"{"notices":[{"id":1,"ts":1766200000000,"text":"Väderapp: klart"}]}"#
        let decoded = try JSONDecoder().decode([String: [WatchNotice]].self, from: Data(json.utf8))
        let notices = try XCTUnwrap(decoded["notices"])
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices[0].id, 1)
        XCTAssertEqual(notices[0].ts, 1766200000000)
        XCTAssertEqual(notices[0].text, "Väderapp: klart")
    }
}
