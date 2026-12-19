import XCTest

/// Det Max råkade ut för: chatten syntes inte när appen öppnades, och tangentbordet gick inte att få bort.
@MainActor final class KeyboardTests: XCTestCase {
    private let app = XCUIApplication()
    private var field: XCUIElement { app.descendants(matching: .any).matching(identifier: "skriv").firstMatch }
    private var last: XCUIElement { app.staticTexts["Sista svaret i chatten."] }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/felsok", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/felsok/\(name).png"))
    }

    private func newestIsJustAboveTheField(_ moment: String, line: UInt = #line) {
        let gap = field.frame.minY - last.frame.maxY
        print("MATT \(moment): falt=\(field.frame) sista=\(last.frame) glapp=\(gap) tangentbord=\(app.keyboards.count)")
        // Under svaret finns knapparna för att kopiera, läsa upp och göra om.
        XCTAssert((5...100).contains(gap), "\(moment): glappet är \(gap)", line: line)
        shot(moment)
    }

    private func keyboard(_ shown: Bool, _ moment: String, line: UInt = #line) {
        let gone = app.keyboards.firstMatch
        XCTAssert(shown ? gone.waitForExistence(timeout: 4) : gone.waitForNonExistence(timeout: 4), moment, line: line)
        sleep(1)
    }

    private func expanded(_ input: XCUIElement, resting: CGRect, line: UInt = #line) {
        XCTAssertGreaterThan(input.frame.width, resting.width + 38, "Skrivfältet ska bli bredare", line: line)
        let gap = app.keyboards.firstMatch.frame.minY - app.buttons["Prata"].frame.maxY
        XCTAssert((0...15).contains(gap), "Glapp till tangentbordet \(gap)", line: line)
    }

    func testChatAndKeyboard() {
        app.launchArguments = ["-demo", "-lang"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        sleep(1)
        newestIsJustAboveTheField("1-oppnad")
        let resting = field.frame

        field.tap()
        keyboard(true, "trycket ska öppna tangentbordet")
        newestIsJustAboveTheField("2-tangentbord")
        expanded(field, resting: resting)
        XCTAssertEqual(field.frame.height, resting.height, accuracy: 1)
        app.typeText("Hej du")
        newestIsJustAboveTheField("3-skrivet")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
        keyboard(false, "ett tryck utanför ska stänga tangentbordet")
        newestIsJustAboveTheField("4-tryckt-bort")
        XCTAssertEqual(field.frame.width, resting.width, accuracy: 1)
        XCTAssertEqual(field.frame.minY, resting.minY, accuracy: 1)

        field.tap()
        keyboard(true, "andra gången")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.95)), withVelocity: 400, thenHoldForDuration: 0.1)
        keyboard(false, "ett drag neråt ska stänga tangentbordet")
        shot("5-dragen-bort")
        XCTAssertEqual(field.frame.width, resting.width, accuracy: 1)
        XCTAssertEqual(field.frame.minY, resting.minY, accuracy: 1)

        // Draget rullade listan en bit. Nästa gång tangentbordet kommer ska det senaste ändå synas.
        field.tap()
        keyboard(true, "efter ett drag")
        newestIsJustAboveTheField("5b-tangentbord-efter-drag")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
        keyboard(false, "stängt igen")
        app.swipeDown()
        sleep(1)
        field.tap()
        keyboard(true, "efter att ha läst högre upp")
        newestIsJustAboveTheField("5c-tangentbord-efter-lasning")
        app.typeText("En lång fråga som behöver flera rader i skrivfältet för att få plats på skärmen")
        sleep(1)
        XCTAssertGreaterThan(field.frame.height, resting.height + 15)
        newestIsJustAboveTheField("5d-flera-rader")

        app.terminate()
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(2)
        newestIsJustAboveTheField("6-tillbaka")
        field.tap()
        keyboard(true, "tredje gången")
        app.typeText("Nytt")
        app.buttons["Skicka"].tap()
        XCTAssert(app.staticTexts["Nytt"].waitForExistence(timeout: 4))
        sleep(2)
        XCTAssertLessThan(app.staticTexts["Nytt"].frame.maxY, field.frame.minY)
        shot("7-skickat")
    }

    func testNoJumpArrowAfterScrolling() {
        app.launchArguments = ["-demo", "-lang", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.swipeDown()
        sleep(1)
        XCTAssertFalse(app.buttons["Hoppa längst ner"].exists)
        shot("36-utan-pil")
    }

    func testLongAnswerIsReadFromTheTop() {
        app.launchArguments = ["-demo", "-lang", "-langsvar", "-klockan", "12"]
        app.launch()
        let answer = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Början på svaret")).firstMatch
        XCTAssert(answer.waitForExistence(timeout: 15))
        sleep(3)
        shot("10-langt-svar")
        sleep(5)
        print("MATT langt svar: \(answer.frame)")
        shot("11-langt-svar-klart")
        XCTAssert((60...140).contains(answer.frame.minY), "svaret börjar på \(answer.frame.minY)")
        let fold = app.buttons["Fäll ihop"]
        XCTAssert(fold.waitForExistence(timeout: 8))
        for _ in 0..<4 where !fold.isHittable { app.swipeUp() }
        fold.tap()
        let expand = app.buttons["Visa hela svaret"]
        XCTAssert(expand.waitForExistence(timeout: 4))
        shot("60-ihopfallt")
        expand.tap()
        XCTAssert(fold.waitForExistence(timeout: 4))
    }

    func testPicturesAndButtons() {
        app.launchArguments = ["-demo", "-bilder", "-klockan", "12"]
        app.launch()
        let picture = app.buttons["Bild 2 av 2"]
        XCTAssert(picture.waitForExistence(timeout: 8))
        sleep(4)
        shot("12-bilder")
        XCTAssert(app.buttons["Kopiera"].isHittable)
        XCTAssertLessThan(picture.frame.maxY, app.buttons["Kopiera"].frame.maxY)
        picture.tap()
        let close = app.buttons["Stäng"]
        XCTAssert(close.waitForExistence(timeout: 4))
        sleep(1)
        shot("13-bild-helskarm")
        close.tap()
        XCTAssert(close.waitForNonExistence(timeout: 4))
        app.buttons["Lägg till bild"].tap()
        XCTAssert(app.buttons["Bilder"].waitForExistence(timeout: 4))
        sleep(1)
        shot("14-lagg-till")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.2)).tap()
        sleep(1)
        field.tap()
        keyboard(true, "efter menyn")
        app.typeText("Vad gör jag fel här?")
        sleep(1)
        shot("15-skrivet")
        // Tom yta bredvid knapparna under svaret, inte på bilderna.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.49)).tap()
        keyboard(false, "stängt")
        XCTAssertFalse(close.exists)
        XCTAssertFalse(app.buttons["Huvudchatten"].exists)
        app.buttons["Meny"].tap()
        XCTAssert(app.buttons["Ny chatt"].firstMatch.waitForExistence(timeout: 4), "menyn öppnas inte")
        XCTAssertFalse(app.buttons["Rutiner och bevakningar"].exists, "rutinerna bor hos bottarna")
        XCTAssertFalse(app.buttons["Huvudchatten"].exists)
        sleep(2)
        shot("16-meny")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        sleep(1)
        app.buttons["Ny chatt"].firstMatch.tap()
        sleep(3)
        shot("17-ny-chatt")
        field.tap()
        app.typeText("Hur mår datorn?")
        app.buttons["Skicka"].tap()
        XCTAssert(app.staticTexts["Hur mår datorn?"].waitForExistence(timeout: 4))
    }

    func testCards() {
        app.launchArguments = ["-demo", "-kort", "-klockan", "12"]
        app.launch()
        let send = app.buttons["Skicka mejlet"]
        XCTAssert(send.waitForExistence(timeout: 8))
        sleep(3)
        shot("18-kort")
        app.buttons["Ändra"].tap()
        XCTAssert(app.buttons["Klar"].waitForExistence(timeout: 4))
        sleep(1)
        shot("19-andra-mejl")
        let subject = app.textFields["Ämne"]
        subject.tap()
        subject.typeText(" igen")
        app.buttons["Klar"].tap()
        XCTAssert(app.buttons["Klar"].waitForNonExistence(timeout: 4))
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", " igen")).firstMatch.waitForExistence(timeout: 4), "ändringen syns inte på kortet")
        XCTAssert(send.exists, "inget får skickas av att man ändrar")
        send.tap()
        XCTAssert(app.staticTexts["Skickat"].waitForExistence(timeout: 4))
        XCTAssertFalse(send.exists)
        app.buttons["Nej"].tap()
        XCTAssert(app.staticTexts["Du sa nej"].waitForExistence(timeout: 4))
        sleep(1)
        shot("20-skickat")
    }

    func testRoutines() {
        app.launchArguments = ["-demo", "-lang", "-bottar", "-klockan", "12"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Bottar"].tap()
        XCTAssert(app.buttons["Nova"].waitForExistence(timeout: 4))
        app.buttons["Nova"].tap()
        XCTAssert(app.buttons["Nova, se uppdrag"].waitForExistence(timeout: 4))
        app.buttons["Nova, se uppdrag"].tap()
        let mine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Påminn mig om gymväskan")).firstMatch
        XCTAssert(mine.waitForExistence(timeout: 4))
        XCTAssert(mine.label.contains("Gemini Neon"))
        XCTAssert(mine.label.contains("Reserv senast · ChatGPT 6.3 Astra"))
        sleep(2)
        shot("21-rutiner")
        let report = app.switches["Morgonrapport"]
        XCTAssertEqual(report.value as? String, "1")
        report.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        sleep(1)
        XCTAssertEqual(report.value as? String, "0")
        mine.tap()
        XCTAssert(app.buttons["lördag"].waitForExistence(timeout: 4))
        sleep(1)
        shot("22-andra-rutin")
        app.buttons["lördag"].tap()
        XCTAssert(app.buttons["lördag"].isSelected)
        app.buttons["Klar"].tap()
        XCTAssert(app.buttons["lördag"].waitForNonExistence(timeout: 4))
        mine.tap()
        XCTAssert(app.buttons["lördag"].waitForExistence(timeout: 4))
        XCTAssert(app.buttons["lördag"].isSelected, "ändringen sparades inte")
        app.buttons["Ta bort"].tap()
        app.alerts.buttons["Ta bort"].tap()
        XCTAssert(mine.waitForNonExistence(timeout: 4))
        sleep(1)
        shot("23-borttagen")
    }

    private func inviteOrkan() {
        field.tap()
        keyboard(true, "för att dra Storm till Orkan")
        let storm = app.buttons["Storm"]
        XCTAssert(storm.waitForExistence(timeout: 4))
        let start = storm.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5))
        let end = storm.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end)
        let close = app.buttons["Stäng av Orkan"]
        guard close.waitForExistence(timeout: 4) else {
            shot("58-orkan-fel")
            XCTFail("Dra från Storm ska aktivera Orkan utan att öppna menyn")
            return
        }
        sleep(1)
        shot("58-orkan")
        app.buttons["Orkan"].tap()
        XCTAssert(app.buttons["Klar"].waitForExistence(timeout: 4))
        sleep(1)
        shot("59-samarbeta")
        app.buttons["Klar"].tap()
        XCTAssert(app.buttons["Klar"].waitForNonExistence(timeout: 4))
        XCTAssert(close.waitForExistence(timeout: 4))
        close.tap()
        XCTAssert(close.waitForNonExistence(timeout: 4))
        if !storm.waitForExistence(timeout: 1) { field.tap() }
        XCTAssert(storm.waitForExistence(timeout: 4))
        XCTAssert(app.buttons["Vind"].isSelected, "Den tidigare nivån ska ligga kvar")
    }

    func testCouncilCanBeInvitedAndDismissedBeforeSending() {
        app.launchArguments = ["-demo", "-lang", "-bottar", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Lägg till bild"].tap()
        XCTAssertFalse(app.buttons["Hämta kavalleriet"].waitForExistence(timeout: 1.5), "Hämta kavalleriet ersätts av Orkan")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        app.buttons["Ny chatt"].firstMatch.tap()
        sleep(1)
        inviteOrkan()
    }

    func testLevelsShowOnlyWithTheKeyboard() {
        app.launchArguments = ["-demo", "-lang", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Ny chatt"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(app.buttons["Gemini"].exists, "bolaget går inte att välja")
        XCTAssertFalse(app.buttons["Storm"].exists, "nivåerna hör ihop med tangentbordet")
        field.tap()
        keyboard(true, "i en ny chatt")
        let storm = app.buttons["Storm"]
        XCTAssert(storm.waitForExistence(timeout: 4))
        XCTAssert(app.buttons["Vind"].isSelected)
        XCTAssert(storm.isHittable)
        XCTAssertLessThan(storm.frame.maxY, field.frame.minY)
        storm.tap()
        sleep(1)
        XCTAssert(storm.isSelected)
        shot("24-nivaer")
    }

    /// Bilderna som jämförs med skissen. Körs i varje bygge.
    func testBeachLook() {
        for (hour, name) in [("12", "dag"), ("18.6", "kvall"), ("23.2", "natt")] {
            app.launchArguments = ["-demo", "-bottar", "-bot", "-klockan", hour]
            app.launch()
            let back = app.buttons["Alla bottar"]
            XCTAssert(back.waitForExistence(timeout: 8))
            XCTAssert(app.buttons["Bara Blocket"].waitForExistence(timeout: 4))
            sleep(2)
            shot("50-bot-\(name)")
            if name == "dag" {
                app.buttons["Loppan, se uppdrag"].tap()
                XCTAssert(app.staticTexts["På eget initiativ"].waitForExistence(timeout: 4))
                sleep(1)
                shot("51-uppdrag")
                app.buttons["Klar"].tap()
                field.tap()
                keyboard(true, "i botens chatt")
                XCTAssert(app.buttons["Vind"].waitForExistence(timeout: 4))
                shot("52-bot-tangentbord")
                app.buttons["Bara Blocket"].tap()
                XCTAssert(app.staticTexts["Bara Blocket"].waitForExistence(timeout: 4))
            }
            back.tap()
            XCTAssert(app.buttons["Nova"].waitForExistence(timeout: 4))
            sleep(3)
            shot("53-stranden-\(name)")
            if name == "kvall" {
                app.buttons["Samla bottar"].tap()
                app.buttons["Nova"].tap()
                app.buttons["Atlas"].tap()
                XCTAssert(app.buttons["Prata tillsammans"].waitForExistence(timeout: 4))
                shot("55-samla-bottar")
                app.buttons["Avbryt val"].tap()
                app.buttons["Kod"].tap()
                XCTAssert(app.buttons["Min väderapp"].waitForExistence(timeout: 4))
                shot("56-senaste-projekt")
                app.buttons["Chatt"].tap()
                let newChat = app.buttons["Ny chatt"].firstMatch
                XCTAssert(newChat.waitForExistence(timeout: 4))
                newChat.tap()
                sleep(2)
                XCTAssertFalse(app.buttons["Starta röstsamtal"].exists)
                XCTAssertFalse(app.buttons["Byt utsikt"].exists)
                XCTAssertFalse(app.buttons["Hur mår datorn?"].exists)
                XCTAssert(app.staticTexts["hälsning"].waitForExistence(timeout: 4))
                XCTAssertEqual(app.staticTexts["hälsning"].label, "God kväll")
                shot("57-ny-chatt")
                inviteOrkan()
                keyboard(true, "skrivfältet ska vara öppet efter modellväljaren")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.23)).tap()
                keyboard(false, "efter Orkan")
                shot("60-efter-orkan")
                // Svepet ska gå från himlen och sanden också, inte bara från ett moln eller vattnet.
                for (y, place) in [(0.3, "himlen"), (0.9, "sanden")] {
                    app.buttons["Bottar"].tap()
                    XCTAssert(app.buttons["Nova"].waitForExistence(timeout: 4))
                    sleep(1)
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: y))
                        .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y)))
                    XCTAssert(app.buttons["Min väderapp"].waitForExistence(timeout: 4), "Svepet från \(place) ska gå tillbaka")
                }
            }
            if name == "dag" {
                app.buttons["Ny bot"].tap()
                sleep(2)
                shot("54-ny-bot")
            }
            app.terminate()
        }
    }

    func testTownRisesWithTheKeyboard() {
        app.launchArguments = ["-demo", "-lang", "-trad", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        sleep(4)
        newestIsJustAboveTheField("8-stad")
        field.tap()
        keyboard(true, "i en sidochatt")
        sleep(2)
        newestIsJustAboveTheField("9-stad-tangentbord")
    }

    func testOngoingAndStopJob() {
        // Pågår nås via genvägen och har inte längre en flik i menyn.
        app.launchArguments = ["-demo", "-lang", "-pagar", "-klockan", "12"]
        app.launch()

        let stop = app.buttons["Stoppa Jämför tågbiljetter till Göteborg"]
        XCTAssert(stop.waitForExistence(timeout: 4))
        XCTAssert(app.staticTexts["Väntar på dig"].exists)
        XCTAssert(app.staticTexts["Aktiva bevakningar"].exists)
        XCTAssert(app.staticTexts["Skärm till datorn"].exists)
        XCTAssert(app.staticTexts["Senaste jobben"].exists)
        sleep(2)
        shot("26-pagar")

        // Svara på väntande förslag direkt i Pågår.
        app.buttons["Nej"].tap()
        XCTAssert(app.staticTexts["Du sa nej"].waitForExistence(timeout: 4))

        // Bekräftelse först: Avbryt ska lämna jobbet igång.
        stop.tap()
        XCTAssert(app.alerts["Stoppa jobbet?"].waitForExistence(timeout: 4))
        sleep(1)
        shot("27-stoppa-bekrafta")
        app.alerts.buttons["Avbryt"].tap()
        XCTAssert(stop.waitForExistence(timeout: 4))

        // Bekräfta stopp: jobbet försvinner från pågående och hamnar under Senaste jobben.
        stop.tap()
        XCTAssert(app.alerts["Stoppa jobbet?"].waitForExistence(timeout: 4))
        app.alerts.buttons["Stoppa"].tap()
        XCTAssert(stop.waitForNonExistence(timeout: 4))
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Stoppat")).firstMatch.waitForExistence(timeout: 4))
        sleep(1)
        shot("28-stoppat")

        // Tryck på ett avslutat jobb för hela svaret och Kör om.
        let recent = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kolla väder och packlista")).firstMatch
        XCTAssert(recent.waitForExistence(timeout: 4))
        recent.tap()
        XCTAssert(app.buttons["Kör om"].waitForExistence(timeout: 4))
        app.buttons["Kör om"].tap()
        XCTAssert(app.buttons["Kör om"].waitForNonExistence(timeout: 4))
        XCTAssert(app.buttons["Stoppa Kolla väder och packlista"].waitForExistence(timeout: 4))

        app.buttons["Stäng"].tap()
        XCTAssert(last.waitForExistence(timeout: 4))

        // Svep åt vänster i chatten ska glida till Kod, och åt höger tillbaka.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        XCTAssert(app.buttons["Min väderapp"].waitForExistence(timeout: 4))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        XCTAssert(last.waitForExistence(timeout: 4))
    }

    func testCallIsSeparateFromChat() {
        app.launchArguments = ["-demo", "-lang", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Lägg till bild"].tap()
        app.buttons["Starta röstsamtal"].tap()
        let hangUp = app.buttons["Lägg på"]
        XCTAssert(hangUp.waitForExistence(timeout: 5))
        XCTAssertFalse(field.isHittable)
        XCTAssertFalse(app.buttons["Pausa samtalet"].exists)
        // Butlern visar både frågan och svaret i samtalets skrollbara historik medan mikrofonen lyssnar vidare.
        let reply = app.staticTexts["Ja, men jag svarar med text här på skärmen."]
        XCTAssert(reply.waitForExistence(timeout: 12))
        shot("34-samtal-svar")
        XCTAssertFalse(app.buttons["Pausa samtalet"].exists)
        XCTAssertFalse(app.buttons["Avbryt svaret och prata"].exists)
        XCTAssertFalse(app.buttons["Välj röst"].exists)
        hangUp.tap()
        XCTAssert(hangUp.waitForNonExistence(timeout: 4))
        XCTAssert(last.waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Är det här ett röstsamtal?"].exists)
    }

    func testCodeProjectConversation() {
        app.launchArguments = ["-demo", "-lang", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Kod"].tap()
        let weather = app.buttons["Min väderapp"]
        XCTAssert(weather.waitForExistence(timeout: 4))
        shot("30-projekt")
        weather.tap()
        let menu = app.buttons["Projektmeny"]
        XCTAssert(menu.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Bygg"].exists || app.buttons["Granska"].exists || app.buttons["Planera"].exists)
        XCTAssertFalse(app.staticTexts["Gemini Neon"].exists || app.staticTexts["ChatGPT 6.3 Astra"].exists)
        menu.tap()
        app.buttons["Ändra team och namn"].tap()
        let helper = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Neon")).firstMatch
        XCTAssert(helper.waitForExistence(timeout: 4))
        XCTAssertTrue(helper.isSelected)
        helper.tap()
        app.buttons["Klar"].tap()
        let job = app.descendants(matching: .any).matching(identifier: "koduppgift").firstMatch
        XCTAssert(job.waitForExistence(timeout: 4))
        let resting = job.frame
        job.tap()
        keyboard(true, "skriv i Kod")
        expanded(job, resting: resting)
        shot("30-kod-tangentbord")
        app.typeText("Byt hälsning")
        app.buttons["Starta uppgift"].tap()
        XCTAssert(app.staticTexts["Jag har kortat hälsningen."].waitForExistence(timeout: 5))
        XCTAssert(job.exists)
        XCTAssertFalse(app.buttons["Visa ändringar"].exists || app.buttons["Spara i projekt"].exists)
        shot("31-kodsvar")
        menu.tap()
        XCTAssert(app.buttons["Ångra filändring"].waitForExistence(timeout: 4))
        for label in ["Spara i projekt", "Förkasta förslag", "Visa svar och råd", "Filer", "Visa ändringar"] {
            XCTAssertFalse(app.buttons[label].exists)
        }
        shot("32-projektmeny")
        app.buttons["Ångra filändring"].tap()
        app.alerts.buttons["Ångra"].tap()
        XCTAssert(app.staticTexts["Ångrat"].waitForExistence(timeout: 4))
        XCTAssert(job.waitForExistence(timeout: 4))
    }

    func testChatDetails() {
        app.launchArguments = ["-demo", "-kod", "-klockan", "12"]
        app.launch()
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "swift.org")).firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Kopiera kod"].exists)
        XCTAssert(app.buttons["Kopiera"].exists)
        shot("29-enkel-text-och-lank")
    }

    func testBringAnswerToBotAndReturn() {
        app.launchArguments = ["-demo", "-lang", "-bottar"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Ta vidare"].tap()
        let bot = app.buttons["Nova"]
        XCTAssert(bot.waitForExistence(timeout: 4))
        shot("58-ta-vidare")
        bot.tap()
        let back = app.buttons["Alla bottar"]
        XCTAssert(back.waitForExistence(timeout: 4))
        XCTAssertTrue((field.value as? String)?.contains("Sista svaret i chatten.") == true)
        back.tap()
        app.buttons["Chatt"].tap()
        XCTAssert(last.waitForExistence(timeout: 4))
    }

    func testTeamFromBeach() {
        app.launchArguments = ["-demo", "-lang", "-bottar"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        app.buttons["Bottar"].tap()
        app.buttons["Samla bottar"].tap()
        app.buttons["Nova"].tap()
        XCTAssertFalse(app.buttons["Prata tillsammans"].exists)
        app.buttons["Atlas"].tap()
        app.buttons["Prata tillsammans"].tap()
        XCTAssert(app.buttons["Ta bort samarbetet"].waitForExistence(timeout: 4))
        XCTAssert(app.buttons["Nova, se uppdrag"].exists)
        shot("59-grupp")
        app.buttons["Ta bort samarbetet"].tap()
        XCTAssertFalse(app.buttons["Ta bort samarbetet"].exists)
    }

    func testBotsAndSearch() {
        app.launchArguments = ["-demo", "-lang", "-bottar", "-klockan", "18.6"]
        app.launch()
        XCTAssert(last.waitForExistence(timeout: 8))
        field.tap()
        app.typeText("Mitt utkast")
        app.buttons["Bottar"].tap()
        let nova = app.buttons["Nova"]
        XCTAssert(nova.waitForExistence(timeout: 4))
        keyboard(false, "Stranden ska ha hela skärmen")
        XCTAssertTrue(app.buttons["Bottar"].isSelected)
        shot("38-bottar")
        nova.tap()
        XCTAssert(app.buttons["Alla bottar"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Sista svaret i chatten."].exists)
        shot("39-bot")
        app.buttons["Alla bottar"].tap()
        XCTAssert(nova.waitForExistence(timeout: 4))
        app.swipeRight()
        XCTAssert(app.buttons["Min väderapp"].waitForExistence(timeout: 4))
        app.swipeLeft()
        XCTAssert(nova.waitForExistence(timeout: 4))
        app.buttons["Chatt"].tap()
        XCTAssert(last.waitForExistence(timeout: 4))
        XCTAssertEqual(field.value as? String, "Mitt utkast")
        app.buttons["Meny"].tap()
        let search = app.buttons["Sök i chattar"]
        XCTAssert(search.waitForExistence(timeout: 4))
        search.tap()
        let input = app.textFields["chattsok"]
        XCTAssert(input.waitForExistence(timeout: 4))
        input.tap()
        input.typeText("Rom")
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Rom i mars")).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Matteprovet")).firstMatch.exists)
        shot("40-sok")
    }
}
