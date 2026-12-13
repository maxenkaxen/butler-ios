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
        XCTAssert((5...60).contains(gap), "\(moment): glappet är \(gap)", line: line)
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
