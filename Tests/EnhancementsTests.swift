import UIKit
import WebKit
import XCTest
@testable import Butlern

final class EnhancementsTests: XCTestCase {
    @MainActor func testTabsOpenBotsAndRestoreTheConversation() throws {
        let chat = ChatModel(demo: true)
        chat.go("trad_priv")
        chat.draft.text = "Min fråga"
        chat.select(.bots)
        XCTAssertTrue(chat.botDirectory)
        XCTAssertFalse(chat.conversation)
        chat.follow(try XCTUnwrap(URL(string: "butlern://bot/vera")))
        XCTAssertTrue(chat.botThread)
        XCTAssertTrue(chat.conversation)
        XCTAssertEqual(chat.screen, .bots)
        chat.draft.text = "Till Vera"
        chat.select(.code)
        XCTAssertFalse(chat.conversation)
        chat.select(.chat)
        XCTAssertEqual(chat.open, "trad_priv")
        XCTAssertEqual(chat.draft.text, "Min fråga")
        chat.go("vera", asBot: true)
        XCTAssertEqual(chat.draft.text, "Till Vera")
        chat.select(.bots)
        XCTAssertTrue(chat.botDirectory)
        chat.select(.chat)
        XCTAssertEqual(chat.open, "trad_priv")
        XCTAssertFalse(chat.botThread)
        XCTAssertEqual(chat.draft.text, "Min fråga")
    }

    @MainActor func testThreeSignsAndSwipes() {
        XCTAssertEqual(ChatModel.Screen.allCases.map(\.title), ["Chatt", "Kod", "Bottar"])
        XCTAssertEqual(ScreenPan.target(from: .code, moved: -80, speed: 0), .bots)
        XCTAssertEqual(ScreenPan.target(from: .bots, moved: 1, speed: 550), .code)
        XCTAssertEqual(ScreenPan.target(from: .bots, moved: -80, speed: -550), .bots)
        XCTAssertEqual(ScreenPan.target(from: .chat, moved: 80, speed: 550), .chat)
        for tab in ChatModel.Screen.allCases {
            let path = SectionSign(section: tab).path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
            XCTAssertGreaterThan(path.boundingRect.width, 18)
            XCTAssertLessThanOrEqual(path.boundingRect.width, 25)
        }
    }

    func testChatKeepsTheAnswerWithoutACodePanel() {
        let parts = RichText.parts("**Här**\n```swift\nlet x = 1\n```\nKlart.")
        XCTAssertEqual(parts.chatText, "**Här**\nlet x = 1\nKlart.")
        XCTAssertTrue(parts.hasCode, "Kodverktygen kan fortfarande använda blockindelningen")
    }

    func testCallVoiceMapsServerNamesAndDefaults() {
        XCTAssertEqual(CallVoice.mattias.serverName, "mattias")
        XCTAssertEqual(CallVoice.sofie.serverName, "sofie")
        XCTAssertNil(CallVoice.phone.serverName)
        XCTAssertEqual(CallVoice.allCases.count, 3)
    }

    func testThreadSearchUsesTitleRecentTextAndPlace() throws {
        let data = Data(#"{"id":"trad_1","title":"Resan med Elsa","model":"auto","updated":1,"unread":0,"last":"Tåget går på fredag"}"#.utf8)
        let thread = try JSONDecoder().decode(ChatThread.self, from: data)
        XCTAssertTrue(SideMenu.matches(thread, place: "Paris", query: "  ELSA  fredag paris "))
        XCTAssertFalse(SideMenu.matches(thread, place: "Paris", query: "Elsa mars"))
        XCTAssertTrue(SideMenu.matches(thread, place: "Paris", query: " "))
    }

    @MainActor func testPagesKeepPlaceOnReconnectAndNeverMixChats() {
        let chat = ChatModel(demo: true)
        chat.go("trad_1")
        let all = (1...164).map { Message(id: $0, bot: "trad_1", role: "assistant", text: "Rad \($0)") }
        chat.latest(Array(all[82...162]), knownThrough: 0)
        XCTAssertTrue(chat.hasEarlier)
        XCTAssertEqual(chat.rows.first?.message.id, 84)
        let first = chat.rows.first?.id
        XCTAssertTrue(chat.prepend(Array(all[2...82])))
        XCTAssertEqual(chat.rows[80].id, first)
        XCTAssertTrue(chat.hasEarlier)
        XCTAssertTrue(chat.prepend(Array(all[0...2])))
        XCTAssertFalse(chat.hasEarlier)
        chat.latest(Array(all.suffix(81)), knownThrough: 163)
        XCTAssertEqual(chat.rows.map(\.message.id), Array(1...164))
        XCTAssertFalse(chat.hasEarlier)
        XCTAssertFalse(chat.prepend(Array(all.suffix(81))))
        chat.go("trad_2")
        chat.latest([Message(id: 200, bot: "trad_2", role: "assistant", text: "Nästa")], knownThrough: 0)
        XCTAssertFalse(chat.prepend(all))
        XCTAssertEqual(chat.rows.count, 1)
        chat.latest([], knownThrough: 200)
        XCTAssertTrue(chat.rows.isEmpty)
    }

    /// Ett stort spel i tre filer, som Kod-modellerna brukar göra det, ska gå att köra i appens egen webbvy.
    @MainActor func testBigGameRunsLive() async throws {
        let rows = (0..<2_400).map { "  moves.push([\($0 % 64), \(($0 * 7) % 64)]); // drag \($0)" }.joined(separator: "\n")
        let script = "const moves = [];\n\(rows)\nconst board = document.getElementById('bräde');\nfor (let i = 0; i < 64; i++) { const s = document.createElement('div'); s.className = 'ruta'; board.appendChild(s); }\ndocument.title = 'klar ' + moves.length;\n"
        XCTAssertGreaterThan(script.utf16.count, 80_000)
        let page = CodeFile(path: "Schack/index.html", text: "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"stil.css\"></head><body><div id=\"bräde\"></div><script src=\"spel.js\"></script></body></html>")
        let files = [page, CodeFile(path: "Schack/stil.css", text: ".ruta { width: 10px; height: 10px; }"), CodeFile(path: "Schack/spel.js", text: script)]
        XCTAssertTrue(files.allSatisfy(\.valid))
        let project = try XCTUnwrap(LiveProject(CodeProject(id: "p", title: "Schack", lead: "", helpers: [], revision: 1, updated: 0, stage: .ready,
                                                            count: 1, files: files, history: [])))
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "ButlernLiveTest", encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#)
        var failure: String?
        let coordinator = CodeWebView.Coordinator { failure = $0 }
        let done = expectation(description: "laddad")
        coordinator.loaded = { done.fulfill() }
        let view = CodeWebView.open(project, rules: try XCTUnwrap(rules), coordinator: coordinator)
        await fulfillment(of: [done], timeout: 20)
        XCTAssertNil(failure)
        let title = try await view.evaluateJavaScript("document.title") as? String
        let squares = try await view.evaluateJavaScript("document.querySelectorAll('.ruta').length") as? Int
        XCTAssertEqual(title, "klar 2400")
        XCTAssertEqual(squares, 64)
        // Moduler används ibland. Det här visar bara om de går, utan att fälla bygget.
        let module = try? await view.callAsyncJavaScript(
            "const s = document.createElement('script'); s.type = 'module'; s.textContent = 'window.modul = 1'; document.body.appendChild(s); await new Promise(r => setTimeout(r, 300)); return String(window.modul);",
            contentWorld: .page) as? String
        try? FileManager.default.createDirectory(atPath: "/tmp/felsok", withIntermediateDirectories: true)
        try? "titel: \(title ?? "-")\nrutor: \(squares ?? -1)\nmodul inline: \(module ?? "-")\n".write(toFile: "/tmp/felsok/live.txt", atomically: true, encoding: .utf8)
    }

    func testLivePreviewKeepsFilesLocalAndDoesNotTouchTheOriginal() throws {
        let page = CodeFile(path: "index.html", text: "<!doctype html><h1>Hej</h1>")
        let safe = try CodeLiveRunner.stage([page], entry: page, protect: true)
        defer { try? FileManager.default.removeItem(at: safe.directory) }
        let html = try String(contentsOf: safe.entryURL, encoding: .utf8)
        XCTAssertTrue(html.hasPrefix("<!doctype html><meta"))
        XCTAssertTrue(html.contains("connect-src file:"))
        XCTAssertTrue(CodeLiveRunner.within(safe.entryURL, root: safe.directory))
        let other = URL(fileURLWithPath: safe.directory.path + "-extra/index.html")
        XCTAssertFalse(CodeLiveRunner.within(other, root: safe.directory))
        XCTAssertThrowsError(try CodeLiveRunner.stage([page], entry: CodeFile(path: "../index.html", text: "")))
        XCTAssertThrowsError(try CodeLiveRunner.stage([page, page], entry: page))
        XCTAssertFalse(page.text.contains("<meta"))
    }

    @MainActor func testBackgroundAnswersKeepTheirOwnDestination() {
        let photo = ReplyTarget(chat: "trad_1", title: "Kamera")
        let code = ReplyTarget(chat: "trad_1", isCode: true, title: "Vädersidan")
        XCTAssertEqual(ReplyTarget.decode(photo.description), photo)
        XCTAssertEqual(ReplyTarget.decode(code.description), code)
        XCTAssertEqual(photo.link, "butlern://chat/trad_1")
        XCTAssertEqual(code.link, "butlern://code/trad_1")
        XCTAssertNil(ReplyTarget.decode(nil))
    }

    func testSpeechCorrectionsRespectAudioTiming() {
        var result = Transcript()
        result.hear("En sjuk sköterska", closes: true, firstSound: 0.25)
        result.hear("En sjuksköterska", closes: true, firstSound: 0.3)
        XCTAssertEqual(result.words, ["En", "sjuksköterska"])
        result.hear("Kom nu", closes: true, firstSound: 2)
        result.hear("Kom in", closes: true, firstSound: 2.01)
        XCTAssertEqual(result.words, ["En", "sjuksköterska", "Kom", "in"])
        result.hear("En sjuksköterska", closes: true, firstSound: 4)
        XCTAssertEqual(result.words.count, 6)
    }

    @MainActor func testInterruptedDictationGoesToOriginalDraft() {
        let chat = ChatModel(demo: true)
        let first = chat.draft
        first.dictating = true
        chat.go("trad_2")
        XCTAssertFalse(chat.sendDictation("Vid sju", into: first, spoken: nil))
        first.dictating = false
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertTrue(chat.draft.text.isEmpty)
        chat.go(nil)
        XCTAssertEqual(chat.draft.text, "Vid sju")
        XCTAssertFalse(chat.sendDictation("nästa vecka", into: first, spoken: nil))
        XCTAssertEqual(chat.draft.text, "Vid sju nästa vecka")
    }

    func testComposerInsetsProgressTracksKeyboardSmoothly() {
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 0), 0, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 34), 0, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 114), 0.5, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 336), 1, accuracy: 0.001)
    }

    func testCodeLiveRunnerSelectsBestEntryAndStagesSandboxFiles() throws {
        let css = CodeFile(path: "css/style.css", text: "body { color: white; }")
        let subIndex = CodeFile(path: "demo/index.html", text: "<h1>Sub</h1>")
        let rootIndex = CodeFile(path: "index.html", text: "<h1>Root</h1>")
        let svg = CodeFile(path: "icon.svg", text: "<svg></svg>")

        XCTAssertNil(CodeLiveRunner.entryFile(in: [css]))
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, svg])?.path, "icon.svg")
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, svg, subIndex])?.path, "demo/index.html")
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, subIndex, rootIndex])?.path, "index.html")

        let staged = try CodeLiveRunner.stage([css, rootIndex], entry: rootIndex)
        defer { try? FileManager.default.removeItem(at: staged.directory) }
        XCTAssertEqual(try String(contentsOf: staged.entryURL, encoding: .utf8), "<h1>Root</h1>")
        let stagedCss = staged.directory.appendingPathComponent("css/style.css")
        XCTAssertEqual(try String(contentsOf: stagedCss, encoding: .utf8), "body { color: white; }")
    }

    func testPinnedThreadsAppearInPinnedSectionFirst() {
        let now = Date().timeIntervalSince1970 * 1000
        let normal = ChatThread(id: "a", title: "Vanlig", model: "auto", updated: now, unread: 0, turn: nil, doing: nil, pinned: false)
        let pinned = ChatThread(id: "b", title: "Viktig", model: "auto", updated: now - 86_400_000 * 5, unread: 0, turn: nil, doing: nil, pinned: true)
        let sections = SideMenu.sections([normal, pinned])
        XCTAssertEqual(sections.map(\.name), ["Fästa", "Idag"])
        XCTAssertEqual(sections.first?.threads.map(\.id), ["b"])
        XCTAssertEqual(SunWidgetState.fixed.wavePhase, 0)
        XCTAssertEqual(SunWidgetState.fixed.sunRise, 0.88, accuracy: 0.001)

        let raw = Data(#"{"path":"C:\\Users\\maxli\\Documents\\Butlern-projekt\\Spel","files":3}"#.utf8)
        let transfer = try? JSONDecoder().decode(PcTransfer.self, from: raw)
        XCTAssertEqual(transfer?.files, 3)
        XCTAssertTrue(transfer?.path.contains("Butlern-projekt") == true)
    }

    @MainActor func testNewChatsStartWithoutMainChatAndRotateThroughSkyAndCities() {
        let chat = ChatModel(demo: true)
        XCTAssertNil(chat.open, "appen ska börja direkt i en ny chatt utan huvudchatt")
        XCTAssertNil(chat.city, "första nya chatten har Himmel & hav")
        XCTAssertEqual(Backdrop.allCases.count, 6)
        XCTAssertEqual(Backdrop.sky.name, "Himmel & hav")
        XCTAssertNil(Backdrop.sky.city)
        XCTAssertEqual(Backdrop.rome.city, .rome)

        // När alla fem städer använts väljs Himmel & hav härnäst
        let next = ChatModel.pickNextBackdrop(after: [.rome, .stockholm, .paris, .tokyo, .newYork], excluding: .rome)
        XCTAssertEqual(next, .sky)

        // En ny chatt roterar bort från nuvarande bakgrund
        chat.go(nil)
        XCTAssertNotNil(chat.city)
    }

    @MainActor func testSpontaneousOpenerKeepsIdentityOnMergeAndClearsWhenLeaving() {
        let chat = ChatModel(demo: true)
        chat.applyOpener("  God kväll Max, hur gick det idag?  ")
        XCTAssertEqual(chat.pendingOpener, "God kväll Max, hur gick det idag?")
        XCTAssertEqual(chat.rows.count, 1)
        XCTAssertTrue(chat.rows[0].isOpener)
        let openerId = chat.rows[0].id

        chat.send("Det gick toppen!")
        XCTAssertEqual(chat.rows.count, 2)
        let userId = chat.rows[1].id

        // När servern sparar tråden behåller både öppningen och Maxs svar sina SwiftUI-id:n
        chat.merge([
            Message(id: 101, bot: "trad_1", role: "assistant", text: "God kväll Max, hur gick det idag?"),
            Message(id: 102, bot: "trad_1", role: "user", text: "Det gick toppen!", key: userId),
        ])
        XCTAssertEqual(chat.rows.map(\.id), [openerId, userId])
        XCTAssertEqual(chat.rows[0].message.id, 101)
        XCTAssertEqual(chat.rows[1].delivery, .sent)

        // Lämnar man en oanvänd öppningsrad rensas den helt
        chat.go(nil)
        chat.applyOpener("Hej igen!")
        XCTAssertEqual(chat.pendingOpener, "Hej igen!")
        chat.go("trad_2")
        XCTAssertNil(chat.pendingOpener)
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertEqual(AskButlerIntent.level, .bris)
    }

    @MainActor func testDraftStaysInItsOwnChatEvenWhenImageArrivesLate() {
        let chat = ChatModel(demo: true)
        chat.draft.text = "Till en ny chatt"
        let newDraft = chat.draft
        newDraft.importing = true
        chat.go("trad_1")
        XCTAssertTrue(chat.draft.text.isEmpty)
        chat.draft.text = "Till ettan"
        newDraft.photos.append(Photo(picked: Data([1])))
        newDraft.importing = false
        XCTAssertTrue(chat.draft.photos.isEmpty)
        chat.go(nil)
        XCTAssertEqual(chat.draft.text, "Till en ny chatt")
        XCTAssertEqual(chat.draft.photos.count, 1)
        chat.applyOpener("Öppning")
        XCTAssertTrue(chat.rows.isEmpty)
        chat.go("trad_1")
        XCTAssertEqual(chat.draft.text, "Till ettan")
        XCTAssertTrue(chat.draft.photos.isEmpty)
    }

    @MainActor func testBotEditKeepsLevelAndResetClearsOnlyThisBot() async throws {
        let chat = ChatModel(demo: true)
        var draft = BotDraft()
        draft.name = "Vera"
        draft.persona = "Hjälper till med musiken."
        draft.level = .storm
        _ = await chat.saveBot(draft, existing: nil)
        let bot = try XCTUnwrap(chat.activeBot)
        var edit = BotDraft(bot: bot, backdrop: .sky)
        edit.name = "Vera Musik"
        XCTAssertEqual(edit.body()["level"] as? String, "storm")
        XCTAssertNil(edit.body()["checkin"], "tider sköts i chatten och ska inte skrivas över")
        XCTAssertEqual(chat.level, .storm)
        chat.choose(.bris)
        XCTAssertEqual(chat.activeBot?.level, .bris)
        chat.draft.text = "Privat"
        chat.go("trad_2")
        chat.draft.text = "Behåll"
        chat.resetBot(bot)
        XCTAssertEqual(chat.draft.text, "Behåll")
        chat.go(bot.id)
        XCTAssertTrue(chat.draft.text.isEmpty)
        XCTAssertNotNil(chat.activeBot)
    }

    func testImageActivityMetadataAndCompression() throws {
        let shot = ButlernActivity(chat: "trad_1", since: .now, kind: "screenshot", prompt: "Vad kostar den?")
        XCTAssertTrue(shot.isImage)
        XCTAssertTrue(shot.isScreenshot)
        XCTAssertEqual(shot.badgeTitle, "Skärmbild")
        XCTAssertEqual(shot.symbolName, "viewfinder")
        XCTAssertEqual(shot.link?.absoluteString, "butlern://chat/trad_1")

        let cam = ButlernActivity(chat: "trad_2", since: .now, kind: "camera")
        XCTAssertTrue(cam.isCamera)
        XCTAssertEqual(cam.badgeTitle, "Kamera")
        XCTAssertEqual(cam.symbolName, "camera.aperture")
        XCTAssertEqual(ButlerImageSource.screenshot.doingText, "Tittar på skärmbilden")
        XCTAssertEqual(ButlerImageSource.camera.doingText, "Tittar på fotot")

        // Skalning av stor bild till maxSide
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1200), format: format).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1200))
        }
        let png = try XCTUnwrap(big.pngData())
        let compressed = try XCTUnwrap(ButlerImagePrep.jpeg(from: png, maxSide: 800))
        let out = try XCTUnwrap(UIImage(data: compressed))
        XCTAssertEqual(out.size.width, 800, accuracy: 1)
        XCTAssertEqual(out.size.height, 400, accuracy: 1)
    }

    @MainActor func testNoticeChoicePerBot() async throws {
        let json = ##"[{"id":"gry","name":"Gry","shape":"cloud","persona":"Letar jobb.","notices":"kvall"},{"id":"nova","name":"Nova","shape":"cloud","persona":"Pratar spel."}]"##
        let decoded = try JSONDecoder().decode([BotProfile].self, from: Data(json.utf8))
        XCTAssertEqual(decoded[0].notices, .evening)
        XCTAssertNil(decoded[1].notices, "en äldre server har inget val, då göms raden")

        let chat = ChatModel(demo: true)
        var draft = BotDraft()
        draft.name = "Nova"
        draft.persona = "Pratar gärna om spel och teknik."
        let refused = await chat.saveBot(draft, existing: nil)
        XCTAssertNil(refused)
        let bot = try XCTUnwrap(chat.bots.first { !$0.isMainButler })
        let problem = await chat.setNotices(.silent, for: bot.id)
        XCTAssertNil(problem)
        XCTAssertEqual(chat.bots.first { $0.id == bot.id }?.notices, .silent)
        XCTAssertFalse(chat.noticesLost)
    }

    @MainActor func testBotsDecodeCreateAndMoods() async throws {
        // Avkodar både GET /api/bots (med state/unread) och POST /api/bots (utan state/unread)
        let listJson = ##"[{"id":"butlern","name":"Butlern","shape":"circle","color":"#141414","brain":"butler","persona":"","checkin":null,"featured":true,"builtin":true,"state":"idle","turn":null,"unread":0,"last":null},{"id":"nova","name":"Nova","shape":"cloud","color":"#7B61FF","brain":"gemini","persona":"Rolig och nyfiken kompis.","checkin":"07:30","featured":false,"builtin":true,"state":"notify","turn":null,"unread":2,"last":{"text":"God morgon!","ts":1,"role":"assistant"}}]"##
        let decoded = try JSONDecoder().decode([BotProfile].self, from: Data(listJson.utf8))
        XCTAssertEqual(decoded.count, 2)
        XCTAssertTrue(decoded[0].isMainButler)
        XCTAssertFalse(decoded[1].isMainButler)
        XCTAssertEqual(decoded[1].botShape, .cloud)
        XCTAssertEqual(decoded[1].unreadCount, 2)
        XCTAssertEqual(decoded[1].expression, .notify)
        XCTAssertEqual(decoded[1].news, "God morgon!")
        XCTAssertNil(decoded[0].news)

        let createdJson = ##"{"id":"coach","name":"Coachen","shape":"pebble","color":"#141414","brain":"claude","persona":"Peppar och planerar träning.","checkin":null,"sleepsAtNight":false,"featured":false,"builtin":false,"created":123}"##
        let created = try JSONDecoder().decode(BotProfile.self, from: Data(createdJson.utf8))
        XCTAssertEqual(created.id, "coach")
        XCTAssertEqual(created.stateName, "idle")
        XCTAssertEqual(created.unreadCount, 0)

        XCTAssertEqual(created.botShape, .drop, "gamla former får den närmaste nya")
        XCTAssertEqual(created.line, "Peppar och planerar träning.")

        // BotDraft-validering, sparande, mood-händelser och djuplänk
        var draft = BotDraft()
        XCTAssertFalse(draft.valid)
        draft.name = "Träningscoachen"
        draft.shape = .cloud
        draft.persona = "Hjälper mig hålla träningsrutiner och peppar kort."
        draft.backdrop = .stockholm
        XCTAssertTrue(draft.valid)

        let chat = ChatModel(demo: true)
        let err = await chat.saveBot(draft, existing: nil)
        XCTAssertNil(err)
        XCTAssertEqual(chat.companions.count, 1)
        let bot = try XCTUnwrap(chat.activeBot)
        XCTAssertEqual(chat.backdrop(of: bot.id), .stockholm)

        let moodEvent = try XCTUnwrap(ServerEvent(line: "data: {\"type\":\"mood\",\"bot\":\"\(bot.id)\",\"mood\":\"wink\"}"))
        chat.handle(moodEvent)
        XCTAssertEqual(chat.activeBotExpression, .wink)

        chat.follow(URL(string: "butlern://bot/nova")!)
        XCTAssertEqual(chat.open, "nova")

        chat.deleteBot(bot)
        XCTAssertTrue(chat.companions.isEmpty)
    }
}
