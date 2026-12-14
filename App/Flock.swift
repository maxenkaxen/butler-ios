import SwiftUI

/// Punkter på bokstäver, i samma koordinater som texten de kommer från.
struct Letters {
    var points: [CGPoint] = []
    var size: CGSize = .zero

    /// Ritar texten osynligt med exakt samma radbrytning som på skärmen och plockar punkter ur bläcket.
    @MainActor init(_ text: some View, width: CGFloat, count: Int) {
        let renderer = ImageRenderer(content: text
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading))
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let (w, h) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return }
        size = CGSize(width: CGFloat(w) / 2, height: CGFloat(h) / 2)
        var ink: [CGPoint] = []
        ink.reserveCapacity(max(0, count))
        // Täta, långa svar har långt fler bläckpunkter än fåglar.
        let step = w * h > 180_000 ? 2 : 1
        for y in Swift.stride(from: 0, to: h, by: step) {
            for x in Swift.stride(from: 0, to: w, by: step) where pixels[(y * w + x) * 4 + 3] > 120 {
                ink.append(CGPoint(x: CGFloat(x) / 2, y: CGFloat(y) / 2))
            }
        }
        // Vi behöver bara blanda de punkter som faktiskt får en fågel.
        let needed = min(ink.count, count)
        for i in 0..<needed {
            let index = Int.random(in: i..<ink.count)
            ink.swapAt(i, index)
        }
        points = Array(ink.prefix(needed))
    }
}

/// Stararna: en flock som svävar när Butlern tänker, skriver vad han gör när han jobbar och landar som svaret.
final class Flock {
    static let birds = 700
    static let side: CGFloat = 18 // ytan går utanför texten åt alla håll, så att flocken får plats
    static let above: CGFloat = 96
    static let below: CGFloat = 96
    static let ring: CGFloat = 26 // cirkelns mitt, räknat från textens vänsterkant
    static let rowHeight: CGFloat = 72
    static let lines = 24 // fåglarna skriver så många rader, resten av ett väldigt långt svar tonas fram
    static let settle = 0.45
    static let outro = 1.0 // flocken flyger iväg när svaret är skrivet

    private static let fly = 1.1
    private static let form = 0.9
    private static let hold = 2.4
    private static let lift = 0.35
    private static let again = 5.0

    enum Phase { case form, hold, lift, fly }

    /// Var i skrivandet flocken är, så många sekunder efter att den började samlas.
    static func phase(_ t: Double) -> Phase {
        if t < form { return .form }
        if t < form + hold { return .hold }
        return t < form + hold + lift ? .lift : .fly
    }

    /// Så lång tid tar det att skriva ett svar.
    static func writing(lines: Double) -> Double { min(3.2, max(0.8, lines * 0.65)) }

    /// Nya ord skrivs snabbt, samma ord först efter en stund så att ett långt jobb inte ser tyst ut.
    static func shouldWrite(_ next: String?, last: String?, flown: Double) -> Bool {
        guard let next else { return false }
        return flown >= (next == last ? again : fly)
    }

    /// Cirkeln snurrar minst så länge, och slungar ut flocken själv om Butlern inte säger vad han gör.
    static let spin = 0.9...2.6
    private static let free = 0.28 // fåglarna far rakt ut innan de vänder mot bokstäverna

    /// Varv i radianer efter så många sekunder. Farten ökar från 7 till 21 radianer i sekunden.
    static func turned(_ t: Double) -> Double {
        let x = min(1, max(0, t / 1.4))
        return 7 * t + 14 * (1.4 * (x * x * x - x * x * x * x / 2) + max(0, t - 1.4))
    }

    private enum Mode { case off, spin, fly, write, land }
    private struct Bird {
        var x, y: Double
        var vx = 0.0, vy = 0.0
        let u, v, pull, phase: Double
    }
    private struct Phrase {
        let text: String
        let letters: Letters
        var origin: CGPoint { CGPoint(x: Flock.side, y: Flock.above + (Flock.rowHeight - letters.size.height) / 2) }
    }

    private var mode = Mode.off
    private var flock: [Bird] = []
    private var next: Phrase?
    private var written: Phrase?
    private var targets: [CGPoint] = []
    private var since = Date.distantPast
    private var previous = Date.distantPast
    private var busy = 0.0
    private var flung = Date.distantPast

    func start(now: Date = .now) {
        next = nil
        written = nil
        targets = []
        busy = 0
        flock = (0..<Self.birds).map { _ in
            let angle = Double.random(in: 0..<(2 * .pi))
            let radius = Double.random(in: 0...1).squareRoot()
            return Bird(
                x: Double(Self.side + Self.ring), y: Double(Self.above + Self.rowHeight / 2),
                u: cos(angle) * radius, v: sin(angle) * radius, pull: .random(in: 0.035...0.085), phase: .random(in: 0...6.28))
        }
        mode = .spin
        since = now
        previous = now
        flung = .distantPast
    }

    @MainActor func say(_ text: String?, width: CGFloat) {
        guard let text, width > 0 else { next = nil; return }
        if next?.text != text || abs((next?.letters.size.width ?? 0) - width) > 1 { next = Phrase(text: text, letters: Letters(WorkText(text: text), width: width, count: Self.birds)) }
    }

    /// Svaret som flocken skriver. Läget på raden räknas i rader: 1.5 är mitt på den andra raden.
    private struct Script {
        var points: [(pen: Double, at: CGPoint)]
        let lines, duration, width: Double
        let rounds: Int // varje fågel hinner skriva flera gånger i ett långt svar

        init(points: [CGPoint], lines: Double, width: CGFloat) {
            self.lines = lines
            self.width = Double(width)
            duration = Flock.writing(lines: lines)
            rounds = max(1, Int(duration / 0.65))
            self.points = points
                .map { (Double(floor($0.y / AnswerText.lineHeight)) + Double($0.x / width), CGPoint(x: $0.x + Flock.side, y: $0.y + Flock.above)) }
                .sorted { $0.0 < $1.0 }
        }

        /// Bokstaven som fågeln skriver just nu.
        func target(_ bird: Int, _ t: Double) -> CGPoint? {
            guard !points.isEmpty else { return nil }
            let slots = Flock.birds * rounds
            for round in 0..<rounds {
                let slot = bird + round * Flock.birds
                let point = points[slot * points.count / slots]
                let e = t - point.pen / lines * duration
                if e > -0.25, e < 0.42 { return point.at }
            }
            return nil
        }
    }
    private var script: Script?

    /// Flocken flyger längs raderna och lämnar orden efter sig.
    @MainActor func land(on text: String, lines: Double, width: CGFloat, now: Date = .now) {
        guard mode != .off, width > 0 else { return }
        let all = Letters(AnswerText(text: text).lineLimit(Self.lines), width: width, count: 4200)
        script = Script(points: all.points, lines: lines, width: width)
        targets = []
        if mode == .spin { fling(now) }
        mode = .land
        since = now
    }

    private static func smooth(_ value: Double) -> Double {
        let x = min(1, max(0, value))
        return x * x * (3 - 2 * x)
    }
    private static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    /// Cirkeln släpper taget: varje fågel far iväg åt sitt håll, med snurren kvar i farten.
    private func fling(_ now: Date) {
        flung = now
        for i in flock.indices {
            let angle = flock[i].phase
            let speed = Double.random(in: 7...22)
            flock[i].vx = (-sin(angle) + cos(angle) * 0.35) * speed
            flock[i].vy = (cos(angle) + sin(angle) * 0.35) * speed * 0.75
        }
    }

    /// Cirkeln med en svans, som en komet som jagar sig själv.
    private func drawRing(_ context: GraphicsContext, _ s: Double) {
        let tight = Self.smooth(s / 1.2)
        let radius = Self.mix(15, 10.5, tight)
        let center = CGPoint(x: Self.side + Self.ring, y: Self.above + Self.rowHeight / 2)
        let turned = Self.turned(s)
        var path = Path()
        for i in flock.indices {
            let back = pow(Double(i) / Double(Self.birds), 1.35) * 5.6
            let angle = turned - back
            let r = radius + flock[i].u * (0.5 + back * 0.42)
            let x = Double(center.x) + cos(angle) * r
            let y = Double(center.y) + sin(angle) * r
            flock[i].x = x
            flock[i].y = y
            let tail = min(5, 1.2 + s * 2)
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + sin(angle) * tail, y: y - cos(angle) * tail))
        }
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))
    }

    func draw(_ context: inout GraphicsContext, size: CGSize, now: Date) {
        guard mode != .off else { return }
        var s = now.timeIntervalSince(since)
        var solid = 0.0 // hur mycket av fåglarna som har blivit riktig text
        if mode == .spin {
            guard s >= (next == nil ? Self.spin.upperBound : Self.spin.lowerBound) else {
                previous = now
                return drawRing(context, s)
            }
            fling(now)
            mode = .fly
            since = now
            s = 0
        }
        let loose = now.timeIntervalSince(flung) < Self.free
        // Det första ordet skrivs så fort fåglarna har slungats ut, de andra efter en stund i luften.
        if mode == .fly, let next, Self.shouldWrite(next.text, last: written?.text, flown: written == nil ? s + Self.fly - Self.free : s) {
            written = next
            targets = next.letters.points.map { CGPoint(x: $0.x + next.origin.x, y: $0.y + next.origin.y) }
            mode = .write
            since = now
            s = 0
        }
        switch mode {
        case .write:
            solid = Self.smooth((s - Self.form + 0.1) / Self.settle) * (1 - Self.smooth((s - Self.form - Self.hold) / Self.lift))
            let phase = Self.phase(s)
            if phase == .lift || phase == .fly { targets = [] }
            if phase == .fly { mode = .fly; since = now }
        case .land:
            let after = s - (script?.duration ?? 0) - 0.3
            solid = Self.smooth((after - Self.outro + 0.4) / 0.4)
            if solid >= 1 { mode = .off; return }
        default: break
        }

        // Samma fart på 60 och 120 Hz.
        let step = min(3, max(0, now.timeIntervalSince(previous)) * 60)
        previous = now
        let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        busy = Self.mix(busy, next == nil ? 0 : 1, 1 - pow(0.97, step))
        let left = Double(Self.side)
        let span = Double(size.width) - 2 * left
        var cx = left + Self.mix(48 + sin(t * 0.5) * 8, span * (0.5 + 0.2 * sin(t * 0.8)), busy)
        var cy = Double(Self.above) + Self.mix(26 + sin(t * 0.9) * 3, 34 + sin(t * 1.6) * 12, busy)
        var w = Self.mix(34, 74 + 20 * sin(t * 1.1), busy)
        var h = Self.mix(13, 17 + 8 * sin(t * 1.9 + 1), busy)
        var faster = 1.0
        if mode == .land, let script {
            // Resten av flocken följer pennan, strax under raden som skrivs.
            let pen = min(script.lines, s / script.duration * script.lines)
            let line = min(floor(pen), max(0, ceil(script.lines) - 1))
            cx = left + min(1, pen - line) * script.width
            cy = Double(Self.above) + (line + 1) * Double(AnswerText.lineHeight) + 30
            w = 52
            h = 13
            faster = 1.8
            let after = max(0, s - script.duration - 0.3)
            cx += after * after * 420
            cy -= after * 40
        }
        let turn = cos(t * 0.8) * 0.3 * busy
        let cosine = cos(turn)
        let sine = sin(turn)
        let drag = pow(targets.isEmpty ? 0.8 : 0.62, step)

        var path = Path()
        for i in flock.indices {
            var b = flock[i]
            let x: Double
            let y: Double
            let pull: Double
            var keep = drag
            if mode == .land, let letter = script?.target(i, s) {
                x = Double(letter.x)
                y = Double(letter.y)
                pull = 0.17
                keep = pow(0.62, step)
            } else if loose {
                x = b.x
                y = b.y
                pull = 0
                keep = pow(0.875, step)
            } else if targets.isEmpty {
                let a = b.u * w
                let wave = sin(b.u * 3.1 + t * 2.1) * h * 0.9 * busy
                let d = b.v * h * (1.05 - abs(b.u) * 0.25) + wave
                x = cx + a * cosine - d * sine + sin(t * 2 + b.phase) * 2.2
                y = cy + a * sine + d * cosine + cos(t * 2.3 + b.phase) * 2
                pull = b.pull * faster
            } else {
                let target = targets[i % targets.count]
                x = Double(target.x)
                y = Double(target.y)
                pull = 0.05 + min(0.2, s * 0.22)
            }
            b.vx = b.vx * keep + (x - b.x) * pull * step
            b.vy = b.vy * keep + (y - b.y) * pull * step
            b.x += b.vx * step
            b.y += b.vy * step
            flock[i] = b
            let speed = max(0.001, hypot(b.vx, b.vy))
            let tail = min(2.6, 0.2 + speed * 0.8) / speed
            path.move(to: CGPoint(x: b.x, y: b.y))
            path.addLine(to: CGPoint(x: b.x - b.vx * tail - 0.01, y: b.y - b.vy * tail))
        }
        var birds = context
        birds.opacity = 1 - solid
        birds.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.15, lineCap: .round))

        if mode == .write, let written, solid > 0 {
            var words = context
            words.opacity = solid
            words.draw(Text(written.text).font(WorkText.font).foregroundStyle(.white), at: written.origin, anchor: .topLeading)
        }
    }
}

/// Ytan som flocken flyger på. Den ligger ovanpå raden och tar ingen egen plats.
struct FlockView: View {
    let flock: Flock
    let width: CGFloat
    /// Höjden på det som flocken skriver.
    var height = Flock.rowHeight
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(paused: phase != .active)) { timeline in
            Canvas { context, size in flock.draw(&context, size: size, now: timeline.date) }
        }
        .frame(width: width + 2 * Flock.side, height: Flock.above + min(height, AnswerText.lineHeight * CGFloat(Flock.lines)) + Flock.below)
        .offset(x: -Flock.side, y: -Flock.above)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WorkText: View {
    static let font = Font.system(size: 18, design: .serif).italic()
    let text: String
    var body: some View { Text(text).font(Self.font) }
}

/// Visar bara det som pennan har hunnit förbi.
struct Written: TextRenderer {
    /// Pennans läge i rader, samma mått som flocken följer.
    var pen: Double
    let width: CGFloat
    /// Rader per sekund.
    let speed: Double

    var animatableData: Double {
        get { pen }
        set { pen = newValue }
    }

    static func shown(_ place: Double, pen: Double, speed: Double) -> Double {
        let x = min(1, max(0, ((pen - place) / speed - 0.12) / 0.3))
        return x * x * (3 - 2 * x)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for (index, line) in layout.enumerated() {
            for run in line {
                for glyph in run {
                    let place = Double(index) + Double(glyph.typographicBounds.rect.minX / max(1, width))
                    let shown = Self.shown(place, pen: pen, speed: speed)
                    guard shown > 0 else { continue }
                    var ink = context
                    ink.opacity = shown
                    ink.draw(glyph)
                }
            }
        }
    }
}

struct AnswerText: View {
    static let spacing: CGFloat = 4
    static let lineHeight: CGFloat = {
        let plain = UIFont.systemFont(ofSize: 18)
        guard let serif = plain.fontDescriptor.withDesign(.serif) else { return plain.lineHeight + spacing }
        return UIFont(descriptor: serif, size: 18).lineHeight + spacing
    }()
    let text: String
    var body: some View {
        Text(RichText.make(text)).font(.system(size: 18, design: .serif)).lineSpacing(Self.spacing)
    }
}
