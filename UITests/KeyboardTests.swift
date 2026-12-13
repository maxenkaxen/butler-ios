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
        XCTAssertEqual(field.frame.height, resting.height, accuracy: 1)
        app.typeText("Hej du")
        newestIsJustAboveTheField("3-skrivet")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
        keyboard(false, "ett tryck utanför ska stänga tangentbordet")
        newestIsJustAboveTheField("4-tryckt-bort")
        XCTAssertEqual(field.frame.minY, resting.minY, accuracy: 1)

        field.tap()
        keyboard(true, "andra gången")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.95)), withVelocity: 400, thenHoldForDuration: 0.1)
        keyboard(false, "ett drag neråt ska stänga tangentbordet")
        shot("5-dragen-bort")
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
        app.buttons["Chattar"].tap()
        XCTAssert(app.buttons["Huvudchatten"].waitForExistence(timeout: 4), "menyn öppnas inte")
        sleep(2)
        shot("16-meny")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        sleep(1)
        app.buttons["Ny chatt"].firstMatch.tap()
        XCTAssert(app.buttons["Hur mår datorn?"].waitForExistence(timeout: 4))
        sleep(3)
        shot("17-ny-chatt")
        app.buttons["Hur mår datorn?"].tap()
        XCTAssert(app.staticTexts["Hur mår datorn?"].waitForExistence(timeout: 4))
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
}
