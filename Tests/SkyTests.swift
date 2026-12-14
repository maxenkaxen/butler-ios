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
        camera.jump(to: SkyScene(place: .code), light: light)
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
        camera.jump(to: SkyScene(place: .voice), light: light)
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

    /// Kör galaxen i 60 bilder per sekund.
    private func run(_ galaxy: inout Galaxy, _ work: Galaxy.Work, _ seconds: Double, from start: Date, look: (Galaxy) -> Void = { _ in }) {
        for frame in 1...Int(seconds * 60) {
            galaxy.follow(work, now: start.addingTimeInterval(Double(frame) / 60), seconds: 1 / 60)
            look(galaxy)
        }
    }

    func testGalaxyGrowsCalmlyWithTheJob() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var galaxy = Galaxy()
        let work = Galaxy.Work.building("a", since: start)
        run(&galaxy, work, 5, from: start)
        XCTAssertLessThan(galaxy.growth, 0.05, "Lugnt i början")
        run(&galaxy, work, 85, from: start.addingTimeInterval(5))
        XCTAssertGreaterThan(galaxy.growth, 0.6)
        XCTAssertLessThan(galaxy.growth, 0.8)
        XCTAssertEqual(galaxy.wave, 0)
        // Nästa steg får en ny tid av servern, men galaxen krymper inte.
        let before = galaxy.growth
        let later = start.addingTimeInterval(90)
        run(&galaxy, .building("a", since: later), 5, from: later)
        XCTAssertGreaterThanOrEqual(galaxy.growth, before)
        // Appen öppnas mitt i ett jobb och kommer snabbt ikapp.
        var opened = Galaxy()
        run(&opened, work, 4, from: later)
        XCTAssertGreaterThan(opened.growth, 0.6)
    }

    func testGalaxyShinesOnceWhenTheCodeIsReadyAndThenRests() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var galaxy = Galaxy()
        run(&galaxy, .building("a", since: start), 30, from: start)
        var waves = 0.0
        run(&galaxy, .done("a"), 12, from: start) { waves = max(waves, $0.wave > 0 && $0.wave < 1 ? $0.wave : 0) }
        XCTAssertGreaterThan(waves, 0.9)
        XCTAssertEqual(galaxy.growth, 1, accuracy: 0.01)
        XCTAssertEqual(galaxy.rest, 1, accuracy: 0.01)
        XCTAssertFalse(galaxy.moving(.done("a")))
        // Ett annat färdigt projekt har ingen ljusvåg.
        waves = 0
        run(&galaxy, .done("b"), 4, from: start) { waves = max(waves, $0.wave) }
        XCTAssertEqual(waves, 0)
        XCTAssertGreaterThan(galaxy.rest, 0.95)
        // Nästa uppgift börjar om från stjärnorna, utan att blossa upp.
        run(&galaxy, .building("b", since: nil), 5, from: start)
        XCTAssertLessThan(galaxy.growth, 0.1)
        run(&galaxy, .none, 8, from: start)
        XCTAssertFalse(galaxy.moving(.none))
        galaxy.jump(to: .done("b"), now: start)
        XCTAssertEqual(galaxy.rest, 1)
    }

    func testGalaxyStarsMatchTheSketch() {
        XCTAssertEqual(GalaxyStar.all.count, 11_000)
        // Värdena kommer från skissen som Max godkände.
        let wanted: [Int: [Float]] = [
            0: [0.85204, -2.44427, 0.02158, 0.68865, 0.24586, 0.03188, 1.5, 0.45186, 0.54784, 0.74327],
            420: [0.12139, 3.46312, 0.02064, 0.1862, -0.05609, 0.03633, 1.25, 0.47277, 0.86629, 0],
            10_999: [0.7647, -5.46987, -0.0171, 0.63533, -0.16707, 0.43473, 1.2502, 0.96785, 0.0415, 0]
        ]
        for (index, numbers) in wanted {
            let star = GalaxyStar.all[index]
            let found: [Float] = [star.a.x, star.a.y, star.a.z, star.a.w, star.b.x, star.b.y, star.b.z, star.b.w, star.c.x, star.c.y]
            for (one, other) in zip(found, numbers) { XCTAssertEqual(one, other, accuracy: 0.0001, "stjärna \(index)") }
        }
    }

    /// Bilderna läggs med byggloggen, så att galaxen kan ses utan telefon.
    func testGalaxyPictures() throws {
        let sky = try XCTUnwrap(SkyRenderer(source: skySource))
        try? FileManager.default.createDirectory(atPath: "/tmp/felsok", withIntermediateDirectories: true)
        let start = Date(timeIntervalSince1970: 1_000_000)
        var sizes: [Int] = []
        for seconds in [2.0, 15, 45, 180] {
            var galaxy = Galaxy()
            galaxy.jump(to: .building("a", since: start), now: start.addingTimeInterval(seconds))
            let image = try XCTUnwrap(sky.picture(of: galaxy, width: 603, height: 1311)?.pngData())
            sizes.append(image.count)
            try? image.write(to: URL(fileURLWithPath: "/tmp/felsok/galax-\(Int(seconds)).png"))
        }
        // Mer ljus och fler stjärnor ger en större bild.
        XCTAssertGreaterThan(sizes[3], sizes[0])
        var galaxy = Galaxy()
        run(&galaxy, .building("a", since: start), 60, from: start)
        for (name, seconds) in [("vag", 2.8), ("vila", 9.0)] {
            run(&galaxy, .done("a"), seconds, from: start)
            try? sky.picture(of: galaxy, width: 603, height: 1311)?.pngData()?.write(to: URL(fileURLWithPath: "/tmp/felsok/galax-\(name).png"))
        }
        // I den här storleken hamnar en bildpunkt exakt i mitten av kärnan. Den får inte bli svart.
        let resting = try XCTUnwrap(sky.picture(of: galaxy, width: 603, height: 1311)?.cgImage)
        let bytes = try XCTUnwrap(resting.dataProvider?.data as Data?)
        for y in 431...433 {
            for x in 300...302 { XCTAssertGreaterThan(bytes[(y * 603 + x) * 4 + 2], 70, "hål i kärnan vid \(x), \(y)") }
        }
    }

    func testRingSpeedsUpAndNeverTurnsBack() {
        let turns = stride(from: 0.0, through: 3, by: 0.1).map(Flock.turned)
        let steps = zip(turns.dropFirst(), turns).map { $0 - $1 }
        XCTAssertEqual(steps.first!, 0.7, accuracy: 0.1)
        XCTAssertEqual(steps.last!, 2.1, accuracy: 0.01)
        for (next, step) in zip(steps.dropFirst(), steps) { XCTAssertGreaterThanOrEqual(next, step - 1e-9) }
    }
}
