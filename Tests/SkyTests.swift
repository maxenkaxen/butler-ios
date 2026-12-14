import MetalKit
import XCTest
@testable import Butlern

@MainActor final class SkyTests: XCTestCase {
    func testDayIsSmoothAndHasLongTwilights() {
        var before = Daylight.at(0)
        XCTAssertEqual(before, Daylight.at(24))
        var twilight = 0.0
        for minute in 1..<1440 {
            let now = Daylight.at(Double(minute) / 60)
            XCTAssertLessThan(abs(now.horizon.x - before.horizon.x), 0.02, "hopp i himlen vid minut \(minute)")
            XCTAssertLessThan(abs(now.night - before.night), 0.02)
            if now.glow > 0.3 { twilight += 1 / 60 }
            before = now
        }
        XCTAssertGreaterThan(twilight, 8)
        XCTAssertEqual(Daylight.at(19.2).view, 1)
        XCTAssertEqual(Daylight.at(12).view, 0)
    }

    func testBeachAppearsOnlyInBotDirectory() {
        let light = Daylight.at(18.6)
        var camera = Camera()
        let beach = SkyScene(place: .beach)
        camera.jump(to: SkyScene(place: .code, working: true), light: light)
        camera.move(to: beach, light: light, seconds: 0.1)
        XCTAssertGreaterThan(camera.shore.value, 0)
        XCTAssertLessThan(camera.shore.value, 1)
        camera.jump(to: beach, light: light)
        XCTAssertEqual(camera.shore.value, 1)
        XCTAssertEqual(camera.northern.value, 0)
        XCTAssertEqual(camera.energy.value, 0)
        XCTAssertTrue(camera.resting(at: beach, light: light))
        XCTAssertEqual(SkyScene(place: .beach, menu: 1).shore, 0)
        for place: SkyScene.Place in [.voice, .chat, .code, .new] {
            camera.jump(to: SkyScene(place: place), light: light)
            XCTAssertEqual(camera.shore.value, 0)
        }
    }

    func testCodeHasItsOwnSkyAndReturnsToChat() {
        let scene = SkyScene(place: .code)
        let light = Daylight.at(12)
        XCTAssertEqual(scene.pitch(light), scene.pitch(.at(23)))
        XCTAssertLessThan(SkyScene(place: .code, typing: true).pitch(light), scene.pitch(light))
        var camera = Camera()
        camera.jump(to: SkyScene(), light: light)
        XCTAssertEqual(camera.northern.value, 0)
        camera.move(to: scene, light: light, seconds: 0.12)
        XCTAssertGreaterThan(camera.northern.value, 0)
        XCTAssertLessThan(camera.northern.value, 1)
        camera.jump(to: scene, light: light)
        XCTAssertEqual(camera.northern.value, 1)
        XCTAssertEqual(camera.energy.value, 0)
        let working = SkyScene(place: .code, working: true)
        camera.move(to: working, light: light, seconds: 0.2)
        XCTAssertGreaterThan(camera.energy.value, 0)
        XCTAssertLessThan(camera.energy.value, 1)
        camera.jump(to: working, light: light)
        XCTAssertEqual(camera.energy.value, 1)
        camera.jump(to: SkyScene(place: .voice, working: true), light: light)
        XCTAssertEqual(camera.northern.value, 0)
        XCTAssertEqual(camera.energy.value, 0)
        let thinking = SkyScene(place: .chat, thinking: true)
        XCTAssertEqual(thinking.energy, 1)
        camera.move(to: thinking, light: light, seconds: 0.2)
        XCTAssertGreaterThan(camera.energy.value, 0)
        XCTAssertLessThan(camera.energy.value, 1)
    }

    func testCameraLandsSoftlyWithoutPassingTheGoal() {
        let light = Daylight.at(12)
        let scene = SkyScene(city: .rome)
        var camera = Camera()
        camera.jump(to: SkyScene(place: .new), light: light)
        XCTAssertTrue(camera.aboveTown)
        var last = camera.pitch.value
        for _ in 0..<300 {
            camera.move(to: scene, light: light, seconds: 1 / 60)
            XCTAssertLessThanOrEqual(camera.pitch.value, last + 0.0001)
            last = camera.pitch.value
        }
        XCTAssertEqual(last, 0.134, accuracy: 0.002)
        XCTAssertTrue(camera.resting(at: scene, light: light))
    }

    func testHorizonRisesAboveTheKeyboard() {
        // Horisontens plats räknat från skärmens överkant. Tangentbordet börjar vid ungefär 0,62.
        func line(_ scene: SkyScene) -> Double { 0.5 + tan(scene.pitch(.at(19))) / 1.1 }
        XCTAssertEqual(line(SkyScene(city: .paris)), 0.62, accuracy: 0.01)
        XCTAssertLessThan(line(SkyScene(city: .paris, typing: true)), 0.5)
        XCTAssertLessThan(line(SkyScene(typing: true)), 0.55)
    }

    func testMenuHidesTheTownSoItCanChange() {
        for city in City.allCases { XCTAssertGreaterThan(SkyScene(city: city, menu: 1).pitch(.at(19)), 0.82) }
    }

    func testEveryThreadKeepsItsCity() {
        XCTAssertEqual(City.of("trad_1"), City.of("trad_1"))
        XCTAssertEqual(Set((0..<60).map { City.of("trad_\($0)") }).count, City.allCases.count)
    }

    func testShadersCompileAndCitiesLoad() throws {
        let sky = try XCTUnwrap(SkyRenderer(source: skySource))
        let queue = try XCTUnwrap(sky.device.makeCommandQueue())
        for city in City.allCases { XCTAssertEqual(SkyRenderer.texture(city, device: sky.device, queue: queue)?.width, 1290, city.name) }
    }

    func testRingSpeedsUpAndNeverTurnsBack() {
        let turns = stride(from: 0.0, through: 3, by: 0.1).map(Flock.turned)
        let steps = zip(turns.dropFirst(), turns).map { $0 - $1 }
        XCTAssertEqual(steps.first!, 0.7, accuracy: 0.1)
        XCTAssertEqual(steps.last!, 2.1, accuracy: 0.01)
        for (next, step) in zip(steps.dropFirst(), steps) { XCTAssertGreaterThanOrEqual(next, step - 1e-9) }
    }
}
