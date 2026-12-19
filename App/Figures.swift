import MetalKit
import SwiftUI

/// Alla aktiviteter bottarna växlar mellan dynamiskt på stranden.
enum BeachActivity: Int, CaseIterable, Equatable {
    case book = 1
    case ball = 2
    case laptop = 3
    case telescope = 4
    case coffee = 5
    case headphones = 6
    case sunglasses = 7
    case bubbles = 8
    case horizon = 9
    case nap = 10

    /// Vilket 3D-föremål som ritas i shadern (0 = bara blick/vila).
    var propCode: Double {
        rawValue <= 8 ? Double(rawValue) : 0
    }

    var title: String {
        switch self {
        case .book: "Läsa en bok"
        case .ball: "Spela boll"
        case .laptop: "Sitta vid datorn"
        case .telescope: "Spana med kikare"
        case .coffee: "Ta en fika"
        case .headphones: "Lyssna på musik"
        case .sunglasses: "Sola"
        case .bubbles: "Blåsa såpbubblor"
        case .horizon: "Titta ut över havet"
        case .nap: "Ta en tupplur"
        }
    }

    private static let day: [BeachActivity] = [.book, .sunglasses, .ball, .horizon, .laptop, .coffee, .headphones, .nap, .bubbles]
    private static let evening: [BeachActivity] = [.telescope, .coffee, .book, .horizon, .laptop, .headphones, .nap, .bubbles]
    static let period = 42.0

    /// Grannarna har olika platser i turordningen och reser sig med några sekunders mellanrum.
    static func localTime(seat: Int, beat: Double, time: Double) -> Double {
        time + Double(seat) * 3.25 + 0.35 * beat
    }

    static func pick(seat: Int, beat: Double, time: Double, night: Double) -> BeachActivity {
        let pool = night > 0.45 ? evening : day
        let cycle = localTime(seat: seat, beat: beat, time: time)
        let slot = max(0, Int(floor(cycle / period)))
        return pool[(slot + max(0, seat)) % pool.count]
    }

    /// Samma takt och rörelse som bollen, koppen och kikaren i bilden.
    func gaze(at time: Double) -> SIMD2<Double> {
        switch self {
        case .book:
            let scan = (time * 0.46).truncatingRemainder(dividingBy: 1)
            return [0.105 * (2 * scan - 1), -0.10]
        case .ball:
            let phase = (time * 0.70).truncatingRemainder(dividingBy: 1)
            return [0.29, -0.15 + 1.16 * phase * (1 - phase)]
        case .laptop: return [sin(time * 2.35) * 0.11, -0.13 + sin(time * 4.8) * 0.014]
        case .telescope: return [0.35, 0.19 + sin(time * 0.62) * 0.04]
        case .coffee:
            let phase = (time / 7).truncatingRemainder(dividingBy: 1)
            func ease(_ low: Double, _ high: Double) -> Double {
                let x = min(1, max(0, (phase - low) / (high - low)))
                return x * x * (3 - 2 * x)
            }
            let sip = ease(0.42, 0.59) * (1 - ease(0.71, 0.90))
            return [-0.31 * (1 - sip), -0.08 + 0.16 * sip]
        case .headphones: return [sin(time * 1.8) * 0.17, 0.05 + abs(sin(time * 3.8)) * 0.05]
        case .sunglasses: return [0.16 * sin(time * 0.45), 0.06]
        case .bubbles: return [0.25 + sin(time * 0.9) * 0.05, 0.16 + sin(time * 1.2) * 0.07]
        case .horizon: return [2.78 + sin(time * 0.3) * 0.15, 0.08]
        case .nap: return [0.09, 0.11]
        }
    }
}

/// Ett moln på sanden: vem det är, vad det känner och var det ligger. Måtten är i punkter.
struct BotFigure: Identifiable, Equatable {
    let id: String
    var shape: BotShape
    var expression = BotExpression.idle
    var x: CGFloat
    /// Var molnet möter sanden.
    var foot: CGFloat
    /// Halva figurens höjd.
    var half: CGFloat
    var shown = true
    /// Hur stark skuggan är, 0 till 1.
    var shade: Float = 1
    /// Ett litet hopp varje gång värdet ändras.
    var hops = 0
    var seat: Int?
    var preferredActivity: BeachActivity?
    var partner: Double?
    var splash: Beach.Splash?
    var whereToLook = 0.0
}

extension BotShape {
    /// Kroppen, ögonen och kulorna som bygger molnet. Samma tal som i skissen.
    struct Build {
        let body: SIMD4<Float>
        let stance: SIMD4<Float>
        let eyes: SIMD4<Float>
        let balls: [SIMD4<Float>]
        /// Dit figuren helst tittar.
        let home: SIMD2<Float>
    }

    var build: Build {
        switch self {
        case .cloud: Build(
            body: [0.62, 0.62, 0.46, 0.03], stance: [0, 1, 1.14, 0], eyes: [-0.017, 0.16, 0.29, 0.02],
            balls: [[-0.080, 0.578, 0.10, 0.419], [0.428, 0.348, 0.10, 0.441], [0.502, -0.219, 0.10, 0.452],
                    [0.050, -0.517, 0.10, 0.466], [-0.408, -0.319, 0.10, 0.458], [-0.528, 0.189, 0.10, 0.438]],
            home: [0.34, -0.16])
        case .drop: Build(
            body: [0.81, 0.71, 0.67, 0.30], stance: [-0.27, 0.98, 1.12, 0], eyes: [-0.03, -0.16, 0.27, 0.012],
            balls: [[0.04, 0.30, 0, 0.44], [0.17, 0.64, 0, 0.26], [0.335, 0.87, 0, 0.145]],
            home: [-0.30, -0.10])
        case .lighthouse: Build(
            body: [0.57, 0.86, 0.52, 0.07], stance: [-0.12, 0.98, 0.92, 1], eyes: [0, 0.14, 0.215, 0.008],
            balls: [[0.02, 0.80, 0, 0.315], [-0.34, -0.70, 0.04, 0.30], [0.36, -0.72, 0.02, 0.27]],
            home: [0.12, -0.10])
        case .shell: Build(
            body: [0.67, 0.68, 0.55, 0.10], stance: [-0.42, 0.98, 0.96, 0], eyes: [0, -0.20, 0.30, 0],
            balls: [[-0.56, -0.03, 0, 0.35], [-0.345, 0.27, 0, 0.375], [0, 0.39, 0, 0.40], [0.345, 0.27, 0, 0.375], [0.56, -0.03, 0, 0.35]],
            home: [0.12, 0.10])
        case .star: Build(
            body: [0.60, 0.58, 0.52, 0.13], stance: [-0.03, 0.87, 0.92, 0], eyes: [0, 0.03, 0.235, 0.01],
            balls: [[0, 0.60, 0, 0.31], [-0.60, 0.16, 0, 0.31], [-0.40, -0.52, 0.02, 0.34], [0.40, -0.52, 0.02, 0.34], [0.60, 0.16, 0, 0.31]],
            home: [-0.07, -0.05])
        case .dog: Build(
            body: [0.75, 0.73, 0.64, 0.05], stance: [-0.21, 0.94, 1.10, 2], eyes: [0, 0.10, 0.27, 0],
            balls: [[-0.63, 0.36, -0.04, 0.23], [-0.79, 0.08, -0.01, 0.25], [-0.82, -0.17, 0.03, 0.22],
                    [0.63, 0.36, -0.04, 0.23], [0.79, 0.08, -0.01, 0.25], [0.82, -0.17, 0.03, 0.22], [0, -0.37, 0.43, 0.33]],
            home: [0.22, -0.12])
        }
    }
}

/// Figurens eget liv: den glider till sin plats, blinkar, tittar, andas, hoppar och växlar dynamiskt mellan strandaktiviteter.
struct FigureMotion {
    private(set) var x, foot, half: Double
    private(set) var seen = 0.0
    private(set) var shade: Double
    /// 1 är glada bågar, -1 är slutna ögon och 0 är öppna.
    private(set) var smile = 0.0
    private(set) var open = 1.0
    private(set) var gaze: SIMD2<Double>
    private(set) var lift = 0.0
    private(set) var squash = 0.0
    private(set) var tilt = 0.0
    private(set) var breath = 0.0
    private(set) var wink = 0.0
    /// Aktivt 3D-föremål (1 bok, 2 boll, 3 laptop, 4 teleskop, 5 kaffe, 6 hörlurar, 7 solglasögon, 8 bubblor) och dess synlighet.
    private(set) var propKind = 0.0
    private(set) var propAlpha = 0.0
    private var aim: SIMD2<Double>
    private var rise = 0.0
    private var give = 0.0
    private var blinkAt = -10.0
    private var nextBlink: Double
    private var nextGlance: Double
    private var splashAt = -1.0
    private var watchingUntil = -1.0
    private var hops: Int
    /// Skiljer figurerna åt så att de inte rör sig i kör.
    let beat: Double

    init(_ figure: BotFigure, at time: Double) {
        x = figure.x
        foot = figure.foot
        half = figure.half
        shade = Double(figure.shade)
        let home = SIMD2<Double>(figure.shape.build.home)
        gaze = home
        aim = home
        hops = figure.hops
        beat = Double(figure.id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 4200 }) / 1000
        nextBlink = time + 1 + beat * 0.6
        nextGlance = time + 0.6 + beat * 0.4
    }

    private static func near(_ from: Double, _ to: Double, _ pace: Double, _ dt: Double) -> Double { from + (to - from) * (1 - exp(-pace * dt)) }

    /// Det figuren ska visa när allt har kommit till ro.
    private static func smile(_ expression: BotExpression) -> Double {
        switch expression {
        case .happy, .notify: 1
        case .sleep: -1
        default: 0
        }
    }

    private static func openness(_ expression: BotExpression) -> Double {
        switch expression {
        case .surprised: 1.15
        case .sad: 0.72
        default: 1
        }
    }

    /// Minska rörelse: rakt till målet, sedan stilla.
    mutating func settle(_ figure: BotFigure, night: Double = 0) {
        x = figure.x
        foot = figure.foot
        half = figure.half
        seen = figure.shown ? 1 : 0
        shade = Double(figure.shade)
        smile = Self.smile(figure.expression)
        open = Self.openness(figure.expression)
        wink = figure.expression == .wink ? 1 : 0
        let available = figure.partner == nil && (figure.expression == .idle || figure.expression == .happy)
        let activity: BeachActivity? = available ? figure.seat.map {
            figure.preferredActivity ?? BeachActivity.pick(seat: $0, beat: beat, time: 0, night: night)
        } : nil
        propKind = activity?.propCode ?? 0
        propAlpha = propKind > 0 ? 1 : 0
        gaze = activity?.gaze(at: 40 + beat * 11) ?? SIMD2(figure.shape.build.home)
        if activity == .nap { smile = -1 }
        (lift, squash, tilt, breath) = (0, 0, 0, 0)
        hops = figure.hops
    }

    mutating func step(_ figure: BotFigure, at time: Double, _ dt: Double, night: Double = 0) {
        x = Self.near(x, figure.x, 7, dt)
        foot = Self.near(foot, figure.foot, 7, dt)
        half = Self.near(half, figure.half, 7, dt)
        seen = Self.near(seen, figure.shown ? 1 : 0, figure.shown ? 8 : 13, dt)
        shade = Self.near(shade, Double(figure.shade), 6, dt)
        let asleep = figure.expression == .sleep
        if hops != figure.hops {
            hops = figure.hops
            if !asleep { rise = 2.5 }
            give = 1.2
        }
        if time > nextBlink {
            blinkAt = time
            nextBlink = time + (.random(in: 0...1) < 0.18 ? 0.26 : .random(in: 2.6...6.8))
        }
        let blink = (time - blinkAt) / 0.17
        open = Self.openness(figure.expression) * (blink < 1 ? pow(abs(1 - 2 * blink), 0.8) : 1)

        let home = SIMD2<Double>(figure.shape.build.home)
        if time > nextGlance {
            nextGlance = time + .random(in: 1.3...4.9)
            let wide = figure.shape == .lighthouse || figure.shape == .star ? 0.45 : figure.shape == .dog ? 0.7 : 0.9
            aim = Bool.random() ? home : SIMD2(.random(in: -0.5...0.5) * wide, .random(in: -0.26...0.16))
            if figure.expression == .notify, lift == 0, .random(in: 0...1) < 0.35 { rise = 1.7 }
        }
        var target: SIMD2<Double> = switch figure.expression {
        case .sleep: [0.12, 0.16]
        case .thinking: [sin(time * 1.1 + beat) * 0.34, 0.20]
        case .sad: [home.x, -0.24]
        default: aim
        }

        // Dynamisk strandlek: varje bot byter aktivitet mellan cykler, och en riktig händelse avbryter alltid leken.
        var wantedProp = 0.0
        var napping = false
        var smilingActivity = false
        var focusedActivity = false
        var groove = 0.0

        if let splash = figure.splash, splash.at != splashAt {
            splashAt = splash.at
            watchingUntil = time + 1.4 + beat * 0.18
            if !asleep && abs(figure.whereToLook) < 0.29 { rise = 1.65 }
        }
        if let direction = figure.partner {
            target = [direction * 0.64, 0.04]
        } else if figure.splash != nil && time < watchingUntil {
            target = [max(-0.74, min(0.74, figure.whereToLook)), 0.31]
        } else if let seat = figure.seat, figure.expression == .idle || figure.expression == .happy {
            let shifted = time + beat * 11
            let phase = BeachActivity.localTime(seat: seat, beat: beat, time: time)
                .truncatingRemainder(dividingBy: BeachActivity.period)
            if phase < 39 || figure.preferredActivity != nil {
                let activity = figure.preferredActivity ?? BeachActivity.pick(seat: seat, beat: beat, time: time, night: night)
                wantedProp = activity.propCode
                target = activity.gaze(at: shifted)
                switch activity {
                case .book, .ball, .laptop, .telescope, .bubbles: focusedActivity = true
                case .coffee: smilingActivity = target.y > -0.02 || sin(shifted * 0.6) > 0.67
                case .headphones:
                    groove = 1
                    smilingActivity = sin(shifted * 0.9) > 0.1
                case .nap: napping = true
                case .sunglasses, .horizon: break
                }
            }
        }

        // Byt bara föremålstyp när förra har tonat ut helt, så inget hoppar.
        if wantedProp > 0 {
            if propKind == wantedProp || propAlpha < 0.02 {
                propKind = wantedProp
                propAlpha = Self.near(propAlpha, 1, 6.5, dt)
            } else {
                propAlpha = Self.near(propAlpha, 0, 9.0, dt)
            }
        } else {
            propAlpha = Self.near(propAlpha, 0, 7.0, dt)
            if propAlpha < 0.005 { propAlpha = 0; propKind = 0 }
        }

        gaze.x = Self.near(gaze.x, target.x, abs(target.x - gaze.x) > 1 ? 2 : 6, dt)
        gaze.y = Self.near(gaze.y, target.y, 6, dt)

        // Den som har något nytt tittar ibland upp med öppna ögon.
        let smiling = figure.expression == .notify && sin(time / 1.9 + beat) < -0.25 ? 0 : Self.smile(figure.expression)
        let targetSmile = napping ? -1 : (focusedActivity ? 0 : (smilingActivity ? 1 : smiling))
        smile = Self.near(smile, targetSmile, 11, dt)
        wink = Self.near(wink, figure.expression == .wink ? 1 : 0, 11, dt)

        if lift > 0 || rise > 0 {
            rise -= 9.5 * dt
            lift += rise * dt
            if lift < 0 {
                lift = 0
                if rise < -0.6 { give = 2.2 }
                rise = 0
            }
        }
        give += (-190 * squash - 13 * give) * dt
        squash += give * dt
        let musicBob = groove * abs(sin(time * 3.8 + beat)) * 0.032
        breath = sin(time / 0.9 + beat) * 0.020 + musicBob
        tilt = sin(time / (1.5 + beat * 0.12) + beat * 2) * 0.028 - sin(gaze.x) * 0.06 + groove * sin(time * 3.8 + beat) * 0.075
    }

    /// Sant när figuren flyttar, hoppar eller tonar in. Då ritas den i full fart.
    func moving(_ figure: BotFigure) -> Bool {
        abs(x - figure.x) > 0.3 || abs(foot - figure.foot) > 0.3 || abs(half - figure.half) > 0.3 ||
            abs(seen - (figure.shown ? 1 : 0)) > 0.01 || lift > 0 || rise != 0 || abs(give) > 0.02 || abs(squash) > 0.002
    }

    /// I samma ordning som Figure i skuggan.
    func values(_ shape: BotShape) -> [SIMD4<Float>] {
        let build = shape.build
        var row: [SIMD4<Float>] = [
            build.body, build.stance, build.eyes,
            SIMD4(Float(x), Float(foot + half * 0.07), Float(half), Float(seen)),
            SIMD4(Float(smile), Float(open), Float(gaze.x), Float(gaze.y)),
            SIMD4(Float(lift * 0.5), Float(squash * 0.5 + breath), Float(tilt * 0.7), Float(wink)),
            SIMD4(Float(shade), Float(beat), Float(propKind), Float(propAlpha)),
        ]
        row += build.balls
        row += Array(repeating: .zero, count: 7 - build.balls.count)
        return row
    }
}

/// Skuggorna för figurerna byggs en gång och delas av alla vyer. Inget här ändras efteråt, så den får byggas i bakgrunden.
final class FigureKit: @unchecked Sendable {
    static let shared = FigureKit()
    static let rows = 14
    static let most = 16

    let device: MTLDevice
    let queue: MTLCommandQueue
    let shadowPass: MTLRenderPipelineState
    let cloudPass: MTLRenderPipelineState

    init?(source: String = figureSource) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: source, options: nil)
            func pass(_ corner: String, _ paint: String) throws -> MTLRenderPipelineState {
                let pipeline = MTLRenderPipelineDescriptor()
                pipeline.vertexFunction = library.makeFunction(name: corner)
                pipeline.fragmentFunction = library.makeFunction(name: paint)
                let color = pipeline.colorAttachments[0]!
                color.pixelFormat = .bgra8Unorm
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: pipeline)
            }
            shadowPass = try pass("shadowCorner", "shadow")
            cloudPass = try pass("cloudCorner", "cloud")
        } catch {
            print("FIGURER \(error)")
            return nil
        }
    }
}

/// Genomskinlig yta som alltid ritar i vald upplösning, oberoende av skärmens.
final class FigureCanvas: MTKView {
    var sharpness: CGFloat = 2 { didSet { if oldValue != sharpness { fit() } } }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
    }

    private func fit() {
        let size = CGSize(width: (bounds.width * sharpness).rounded(), height: (bounds.height * sharpness).rounded())
        guard size.width >= 1, size.height >= 1, size != drawableSize else { return }
        drawableSize = size
        if enableSetNeedsDisplay { setNeedsDisplay() }
    }
}

/// Molnen, ritade ovanpå himlen. Vyn tar aldrig emot tryck.
struct FigureStage: UIViewRepresentable {
    let figures: [BotFigure]
    var sharpness: CGFloat = 2
    /// Falskt för små bilder i väljaren, som ritas en gång.
    var moves = true
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    func makeCoordinator() -> FigureRenderer? { FigureRenderer() }

    func makeUIView(context: Context) -> FigureCanvas {
        let view = FigureCanvas(frame: .zero, device: context.coordinator?.kit.device)
        view.autoResizeDrawable = false
        view.delegate = context.coordinator
        view.colorPixelFormat = .bgra8Unorm
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: FigureCanvas, context: Context) {
        guard let renderer = context.coordinator else { return }
        let active = phase != .background, frozen = still || !moves
        let changed = renderer.figures != figures || renderer.frozen != frozen || renderer.active != active
        renderer.figures = figures
        renderer.frozen = frozen
        renderer.active = active
        view.sharpness = sharpness
        view.enableSetNeedsDisplay = frozen
        view.isPaused = frozen || phase != .active
        if frozen, changed { view.setNeedsDisplay() }
    }

    static func dismantleUIView(_ view: FigureCanvas, coordinator: FigureRenderer?) {
        view.isPaused = true
        view.delegate = nil
    }
}

@MainActor
final class FigureRenderer: NSObject, MTKViewDelegate {
    let kit: FigureKit
    var figures: [BotFigure] = []
    var frozen = false
    var active = true
    private var motions: [String: FigureMotion] = [:]
    private var previous = CACurrentMediaTime()
    // Ett helt antal dag- och nattvarv. Samma aktivitet om stranden öppnas igen.
    private let began = CACurrentMediaTime() - Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3024)

    init?(kit: FigureKit? = FigureKit.shared) {
        guard let kit else { return nil }
        self.kit = kit
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let size = view.bounds.size
        guard active, size.width > 4, size.height > 4, view.drawableSize.width > 4 else { return }
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0, now - previous))
        previous = now
        let light = Daylight.at(Daylight.hour())
        let data = values(at: now - began, dt, night: Double(light.night))
        let stage = [SIMD4(Float(size.width), Float(size.height), 0, 0),
                     SIMD4(light.night, light.glow, Float(frozen ? 40 : now - began), Float(size.width / view.drawableSize.width))]
        guard let target = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = kit.queue.makeCommandBuffer() else { return }
        paint(commands, to: target, stage: stage, data)
        commands.present(drawable)
        commands.commit()
        let info = ProcessInfo.processInfo
        let tired = info.isLowPowerModeEnabled || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        // Lugna figurer klarar sig med 30 bilder i sekunden. När de flyttar sig, till exempel in i och ut ur en chatt, behövs full fart.
        let moving = figures.contains { figure in motions[figure.id]?.moving(figure) == true }
        let pace = moving ? (tired ? 60 : 120) : tired ? 20 : 30
        if view.preferredFramesPerSecond != pace { view.preferredFramesPerSecond = pace }
    }

    /// De som ligger längst bort ritas först.
    private func values(at now: Double, _ dt: Double, night: Double) -> [SIMD4<Float>] {
        let known = Set(figures.map(\.id))
        motions = motions.filter { known.contains($0.key) }
        for figure in figures {
            var motion = motions[figure.id] ?? FigureMotion(figure, at: now)
            if frozen { motion.settle(figure, night: night) } else { motion.step(figure, at: now, dt, night: night) }
            motions[figure.id] = motion
        }
        var drawn: [(shape: BotShape, motion: FigureMotion)] = []
        for figure in figures {
            guard let motion = motions[figure.id], motion.seen > 0.01, motion.half > 2 else { continue }
            drawn.append((shape: figure.shape, motion: motion))
        }
        drawn.sort { $0.motion.foot < $1.motion.foot }
        var data: [SIMD4<Float>] = []
        for item in drawn.prefix(FigureKit.most) { data += item.motion.values(item.shape) }
        return data
    }

    private func paint(_ commands: MTLCommandBuffer, to target: MTLRenderPassDescriptor, stage: [SIMD4<Float>], _ data: [SIMD4<Float>]) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: target) else { return }
        let count = data.count / FigureKit.rows
        if count > 0 {
            let width = MemoryLayout<SIMD4<Float>>.stride
            encoder.setVertexBytes(stage, length: width * stage.count, index: 0)
            encoder.setVertexBytes(data, length: width * data.count, index: 1)
            encoder.setFragmentBytes(stage, length: width * stage.count, index: 0)
            encoder.setFragmentBytes(data, length: width * data.count, index: 1)
            // Alla skuggor först, så att ingen figur får en annans skugga över sig.
            for pass in [kit.shadowPass, kit.cloudPass] {
                encoder.setRenderPipelineState(pass)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
        }
        encoder.endEncoding()
    }
}

/// En ensam figur, till exempel när man väljer form.
struct BotFigureView: View {
    let shape: BotShape
    var expression = BotExpression.idle
    var size: CGFloat = 44
    var animated = false
    var hops = 0

    var body: some View {
        // Rummet runt om behövs för skuggan och hoppet.
        let room = size * 1.5
        FigureStage(figures: [BotFigure(id: shape.rawValue, shape: shape, expression: expression, x: room * 0.53, foot: room * 0.82, half: size * 0.46, hops: hops)],
                    sharpness: 3, moves: animated)
            .frame(width: room, height: room)
            .padding(-size * 0.25)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
