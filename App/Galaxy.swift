import Foundation

/// Galaxen bakom Kod. Stjärnorna på himlen samlas i samma takt som jobbet går, och ljuset går ut genom armarna när koden är klar.
struct Galaxy {
    enum Work: Equatable {
        case none
        /// Tiden är när steget började, om servern har svarat än.
        case building(String, since: Date?)
        case done(String)
    }

    /// Hur mycket som är byggt, 0 till 1.
    private(set) var growth = 0.0
    /// Ljusvågens väg ut genom armarna, 0 när den inte syns.
    private(set) var wave = 0.0
    /// 1 när galaxen ligger dämpad bakom svaret.
    private(set) var rest = 0.0

    private var project: String?
    private var age = 0.0
    private var finish: (clock: Double, from: Double)?

    /// Halva galaxen finns efter ungefär en minut. Sedan går det allt långsammare, så att den aldrig blir klar före koden.
    static func size(after seconds: Double) -> Double { 1 - exp(-pow(max(0, seconds) / 78, 1.12)) }

    /// Något rör sig så att bilden behöver ritas tätare.
    func moving(_ work: Work) -> Bool {
        switch work {
        case .building: true
        case .done: finish != nil || growth < 0.995 || rest < 0.995
        case .none: growth > 0.002 || rest > 0.002
        }
    }

    mutating func follow(_ work: Work, now: Date, seconds: Double) {
        let dt = min(0.1, max(0, seconds))
        switch work {
        case .building(let id, let since):
            if project != id || finish != nil { age = 0 }
            project = id
            finish = nil
            // Servern börjar om tiden när råden är klara. Galaxen fortsätter där den var.
            age = max(age + max(0, seconds), since.map { now.timeIntervalSince($0) } ?? 0)
            let target = Self.size(after: age)
            // En färdig galax löses upp medan den fortfarande är dämpad.
            if growth < target + 0.1 { rest = Self.near(rest, 0, 1.2, dt) }
            growth = Self.near(growth, target, 1.4, dt)
            wave = 0
        case .done(let id):
            if project == id, finish == nil, age > 0 { finish = (0, growth) }
            if project != id { finish = nil }
            project = id
            age = 0
            if let (before, from) = finish {
                let clock = before + dt
                growth = from + (1 - from) * Self.ease(clock / 2.6)
                wave = clock < 1.5 ? 0 : min(1, (clock - 1.5) / 3.4)
                rest = max(rest, Self.ease((clock - 4.2) / 4))
                finish = clock < 8.4 ? (clock, from) : nil
            } else {
                // Ett gammalt projekt öppnas: galaxen finns redan, dämpad och utan ljusvåg.
                if growth < 0.05 { rest = 1 }
                growth = Self.near(growth, 1, 1.2, dt)
                rest = Self.near(rest, 1, 1.2, dt)
                wave = 0
            }
        case .none:
            project = nil
            age = 0
            finish = nil
            wave = 0
            growth = Self.near(growth, 0, 0.9, dt)
            if growth < 0.1 { rest = Self.near(rest, 0, 1.2, dt) }
        }
    }

    /// Utan rörelse: rakt till där galaxen ska vara.
    mutating func jump(to work: Work, now: Date) {
        self = Galaxy()
        switch work {
        case .none: break
        case .building(let id, let since):
            project = id
            age = since.map { max(0, now.timeIntervalSince($0)) } ?? 0
            growth = Self.size(after: age)
        case .done(let id):
            project = id
            growth = 1
            rest = 1
        }
    }

    private static func near(_ value: Double, _ goal: Double, _ pace: Double, _ dt: Double) -> Double {
        value + (goal - value) * (1 - exp(-pace * dt))
    }

    private static func ease(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

/// En stjärna, i samma ordning som skuggan läser den.
struct GalaxyStar {
    var a: SIMD4<Float> // radie, vinkel, höjd, tur
    var b: SIMD4<Float> // plats på himlen, storlek, ton
    var c: SIMD4<Float> // slump, ljus på himlen

    /// Samma stjärnor varje gång.
    static let all: [GalaxyStar] = {
        var dice = Dice()
        return (0..<11_000).map { make($0, &dice) }
    }()

    private struct Dice {
        var seed: UInt32 = 7
        mutating func roll() -> Double {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Double(seed) / 4_294_967_296
        }
        mutating func bell() -> Double {
            let length = sqrt(-2 * log(roll() + 1e-9))
            return length * cos(6.28318 * roll())
        }
    }

    private static func make(_ i: Int, _ dice: inout Dice) -> GalaxyStar {
        let radius: Double, height: Double
        var angle: Double
        let kind = dice.roll()
        if kind < 0.20 {
            // Kärnan
            radius = abs(dice.bell()) * 0.13
            angle = dice.roll() * 6.283
            height = dice.bell() * 0.055 * exp(-radius * 3)
        } else if kind < 0.86 {
            // Armarna
            let far: Double = -log(1 - dice.roll() * 0.97) * 0.36
            radius = 0.07 + min(1.35, far)
            let main = dice.roll() < 0.8
            let arm: Double = (dice.roll() * 2).rounded(.down) * Double.pi + (main ? 0 : 1.57)
            let spread: Double = 0.20 + 0.10 / (radius + 0.2)
            angle = arm - log(radius / 0.08) * 2.55
            angle += dice.bell() * spread
            height = dice.bell() * 0.016
        } else {
            radius = sqrt(dice.roll()) * 1.25
            angle = dice.roll() * 6.283
            height = dice.bell() * 0.02
        }
        let visible = i < 420
        let big = dice.roll()
        var size = 1.25 + pow(big, 4) * 1.9
        if visible { size = 1.5 + pow(big, 7) * 9 } else if big > 0.992 { size = 7 + dice.roll() * 5 }
        let turn = min(0.80, 0.02 + radius * 0.60 + dice.roll() * 0.16)
        let x = (dice.roll() - 0.5) * 0.52
        let y = (dice.roll() - 0.5) * 1.02
        let tone = dice.roll()
        let chance = dice.roll()
        let shine = visible ? 0.35 + 0.65 * dice.roll() : 0
        return GalaxyStar(
            a: SIMD4(Float(radius), Float(angle), Float(height), Float(turn)),
            b: SIMD4(Float(x), Float(y), Float(size), Float(tone)),
            c: SIMD4(Float(chance), Float(shine), 0, 0)
        )
    }
}
