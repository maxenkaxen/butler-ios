import XCTest
@testable import Butlern

@MainActor final class BeachTests: XCTestCase {
    private func bot(_ id: String, text: String? = nil, unread: Int = 0) -> BotProfile {
        BotProfile(id: id, name: id.capitalized, shape: "cloud", persona: "Hjälper till med något.", unread: unread,
                   last: text.map { BotLast(text: $0, ts: 1, role: "assistant") })
    }

    func testFigureShadersCompile() throws { XCTAssertNotNil(FigureKit(source: figureSource)) }

    func testEveryShapeFillsItsRow() {
        for shape in BotShape.allCases {
            let figure = BotFigure(id: "a", shape: shape, x: 10, foot: 20, half: 30)
            XCTAssertEqual(FigureMotion(figure, at: 0).values(shape).count, FigureKit.rows, shape.rawValue)
        }
        XCTAssertLessThanOrEqual(FigureKit.rows * FigureKit.most * 16, 4096, "mer får inte skickas till grafikkretsen på en gång")
    }

    func testCloudsLieOnTheSandWithoutCoveringEachOther() {
        for size in [CGSize(width: 402, height: 874), CGSize(width: 375, height: 812), CGSize(width: 440, height: 956)] {
            for count in 1...11 {
                let spots = Beach.spots(count, in: size)
                XCTAssertEqual(spots.count, count)
                for (index, spot) in spots.enumerated() {
                    XCTAssertGreaterThanOrEqual(spot.x - spot.half, 0, "\(count) bottar")
                    XCTAssertLessThanOrEqual(spot.x + spot.half, size.width, "\(count) bottar")
                    XCTAssertGreaterThan(spot.foot, size.height * 0.60, "ingen ligger i vattnet")
                    XCTAssertLessThan(spot.foot + 30, size.height - 10)
                    for other in spots[(index + 1)...] {
                        let apart = hypot(spot.x - other.x, spot.foot - other.foot)
                        XCTAssertGreaterThan(apart, min(spot.half, other.half) * 1.4, "\(count) bottar ligger på varandra")
                    }
                }
            }
        }
    }

    func testTheOpenBotGlidesToTheTopAndTheOthersLeave() throws {
        let bots = [bot("gry"), bot("texas")], size = CGSize(width: 402, height: 874)
        let beach = Beach.figures(bots, talking: nil, expression: { _ in .idle }, keyboard: false, size: size, top: 62)
        XCTAssertTrue(beach.allSatisfy(\.shown))
        let chat = Beach.figures(bots, talking: "gry", expression: { _ in .thinking }, keyboard: false, size: size, top: 62)
        XCTAssertEqual(chat.map(\.shown), [true, false])
        XCTAssertEqual(chat[0].x, 201)
        XCTAssertLessThan(chat[0].foot, 200)
        XCTAssertNotEqual(chat[0].hops, beach[0].hops)

        var motion = FigureMotion(beach[0], at: 0)
        for step in 1...90 { motion.step(chat[0], at: Double(step) / 30, 1 / 30) }
        XCTAssertEqual(motion.x, 201, accuracy: 1)
        XCTAssertEqual(motion.foot, Double(chat[0].foot), accuracy: 1)
        XCTAssertEqual(motion.lift, 0, accuracy: 0.001, "hoppet ska landa")
        XCTAssertEqual(motion.squash, 0, accuracy: 0.02)
    }

    func testSleepingBotsKeepTheirEyesClosedAndStillPeopleSeeNoMotion() {
        var figure = BotFigure(id: "posten", shape: .shell, expression: .sleep, x: 100, foot: 600, half: 44)
        var motion = FigureMotion(figure, at: 0)
        for step in 1...120 { motion.step(figure, at: Double(step) / 30, 1 / 30) }
        XCTAssertEqual(motion.smile, -1, accuracy: 0.01)
        figure.expression = .happy
        figure.x = 300
        motion.settle(figure)
        XCTAssertEqual([motion.x, motion.smile, motion.lift, motion.tilt], [300, 1, 0, 0])
    }

    func testOnlyUnreadWordsFromTheBotAreSaidAloud() {
        XCTAssertNil(bot("gry", text: "Hej", unread: 0).news)
        XCTAssertEqual(bot("gry", text: "Jag kollade **Tradera** också. Där finns en.", unread: 1).news, "Jag kollade Tradera också")
        let long = bot("gry", text: "Jag tittade igenom alla sidor som brukar ha sådant här och hittade till slut något som passar dig", unread: 2).news
        XCTAssertEqual(long?.hasSuffix("…"), true)
        XCTAssertLessThan(long?.count ?? 99, 59)
    }

    func testRoutinesKnowTheirBotAndRemovalSaysWhatIsLost() async throws {
        let json = #"[{"id":"koll_nyheter","kind":"auto","text":"Nyheter","when":"Varje dag","on":true,"bot":"gry","editable":false,"removable":false}]"#
        XCTAssertEqual(try JSONDecoder().decode([Routine].self, from: Data(json.utf8)).first?.bot, "gry")
        let chat = ChatModel(demo: true)
        let nova = bot("nova")
        XCTAssertTrue(chat.farewell(nova).contains("stängs av eller tas bort"))
        await chat.routines.load(from: nil)
        XCTAssertTrue(chat.farewell(nova).contains("stängs av: Morgonrapport"))
        XCTAssertTrue(chat.farewell(nova).contains("tas bort: Påminn mig om gymväskan och Fråga hur matteprovet gick"))
        XCTAssertFalse(chat.farewell(bot("otis")).contains("stängs av"))
    }

    func testInitiativesSayWhenInWords() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = Date(timeIntervalSince1970: 1_797_260_400) // 14 december 2026 kl. 16.00
        func day(_ ago: Double) -> String { BotInitiative(id: 1, ts: (now.timeIntervalSince1970 - ago) * 1000, text: "").day(now: now, calendar: calendar) }
        XCTAssertEqual(day(0), "16:00")
        XCTAssertEqual(day(86_400), "Igår")
        XCTAssertEqual(day(3 * 86_400), "I fredags")
        XCTAssertTrue(day(20 * 86_400).contains("24"))
    }

    func testBeachActivitiesRotateDynamicallyAndRespectDayAndNight() {
        let daySequence = (0..<8).map { BeachActivity.pick(seat: 0, beat: 0.3, time: Double($0) * 42, night: 0) }
        XCTAssertGreaterThan(Set(daySequence).count, 4, "samma bot ska växla mellan olika aktiviteter över tid")
        XCTAssertFalse(daySequence.contains(.telescope), "teleskopet hör hemma på kvällen/natten")

        let nightSequence = (0..<10).map { BeachActivity.pick(seat: 0, beat: 0.3, time: Double($0) * 42, night: 0.9) }
        XCTAssertTrue(nightSequence.contains(.telescope), "teleskopet ska dyka upp på natten")
        XCTAssertFalse(nightSequence.contains(.sunglasses), "solglasögon hör till dagen")
        XCTAssertFalse(nightSequence.contains(.ball), "strandbollen hör till dagen")

        let neighbors = (0..<4).map { BeachActivity.pick(seat: $0, beat: 0.3, time: 10, night: 0) }
        XCTAssertGreaterThan(Set(neighbors).count, 2, "grannar ska inte alltid göra samma sak")

        let figure = BotFigure(id: "nova", shape: .cloud, x: 120, foot: 640, half: 44, seat: 1)
        var motion = FigureMotion(figure, at: 0)
        for step in 1...45 { motion.step(figure, at: Double(step) / 30, 1 / 30, night: 0.9) }
        XCTAssertGreaterThanOrEqual(motion.propKind, 0)
        XCTAssertLessThanOrEqual(motion.propAlpha, 1)
        XCTAssertEqual(motion.values(.cloud).count, FigureKit.rows)
    }

    func testSixNeighborsHaveDifferentHobbiesAndAllTenCanBeSeen() {
        var seen = Set<BeachActivity>()
        let seeds = [3.87, 0.30, 2.98, 3.75, 1.07, 0.44]
        for light in [0.0, 0.91] {
            for seconds in stride(from: 0.0, through: 420.0, by: 1.0) {
                let picks = seeds.enumerated().map { seat, seed in
                    BeachActivity.pick(seat: seat, beat: seed, time: seconds, night: light)
                }
                XCTAssertEqual(Set(picks).count, seeds.count)
                seen.formUnion(picks)
            }
        }
        XCTAssertEqual(seen, Set(BeachActivity.allCases))
    }

    func testPreferredActivityStopsWhenThereIsWorkAndAlsoWorksWithReducedMotion() {
        let cloud = bot("nova")
        let choices: [String: BeachActivity] = ["nova": .headphones]
        func place(_ who: BotProfile, talking: String? = nil) -> BotFigure {
            Beach.figures([who], talking: talking, expression: { _ in .idle }, keyboard: false,
                          size: CGSize(width: 402, height: 874), top: 60, activities: choices)[0]
        }
        let figure = place(cloud)
        var motion = FigureMotion(figure, at: 0)
        motion.settle(figure)
        XCTAssertEqual(motion.propKind, BeachActivity.headphones.propCode)
        XCTAssertEqual(motion.propAlpha, 1)
        XCTAssertEqual(motion.tilt, 0)
        XCTAssertNil(place(cloud, talking: cloud.id).preferredActivity)
        let unread = place(bot("nova", text: "Hej", unread: 1))
        XCTAssertNil(unread.preferredActivity)
        for i in 1...45 { motion.step(unread, at: Double(i) / 30, 1.0 / 30) }
        XCTAssertEqual(motion.propAlpha, 0)
        var sleeping = figure
        sleeping.expression = .sleep
        motion.settle(sleeping)
        XCTAssertEqual(motion.propAlpha, 0)
    }

    func testBotOnBeachLeavesItsLastExpressionWhenStartingWork() throws {
        let chat = ChatModel(demo: true)
        let nova = bot("nova")
        chat.handle(try XCTUnwrap(ServerEvent(line: #"data: {"type":"mood","bot":"nova","mood":"wink"}"#)))
        XCTAssertEqual(chat.expression(of: nova), .wink)
        chat.handle(try XCTUnwrap(ServerEvent(line: #"data: {"type":"state","bot":"nova","turn":"dots"}"#)))
        XCTAssertEqual(chat.expression(of: nova), .idle)
    }

    func testEveryShapeCanChangeActivityWithoutMovingItsFeet() {
        for shape in BotShape.allCases {
            var figure = BotFigure(id: "ny", shape: shape, x: 180, foot: 600, half: 52, seat: 0)
            var motion = FigureMotion(figure, at: 0)
            var time = 0.0
            for activity in BeachActivity.allCases {
                figure.preferredActivity = activity
                for _ in 1...65 {
                    time += 1.0 / 30
                    motion.step(figure, at: time, 1.0 / 30)
                }
                XCTAssertEqual(motion.propKind, activity.propCode)
                XCTAssertEqual(motion.foot, 600, accuracy: 0.01)
                for vector in motion.values(shape) {
                    XCTAssertTrue(vector.x.isFinite && vector.y.isFinite && vector.z.isFinite && vector.w.isFinite)
                }
            }
        }
    }
}
