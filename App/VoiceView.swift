import SwiftUI
import UIKit

/// Flocken när Max pratar. Under diktering ritar den orden på skärmen; i samtal flyger den fritt över den skrollbara texten.
final class VoiceFlock {
    enum Mode: Equatable { case dictation, listening, thinking, answering, paused }

    static let birds = 560
    static let writers = 44 // så många fåglar skriver varje ord under diktering
    static let margin: CGFloat = 28
    static let font = Font.system(size: 30, design: .serif)
    static let line: CGFloat = 42
    private static let uiFont: UIFont = {
        let plain = UIFont.systemFont(ofSize: 30)
        return plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 30) } ?? plain
    }()

    static func mode(inCall: Bool, state: Voice.State, hasLiveAnswer: Bool) -> Mode {
        guard inCall else { return .dictation }
        switch state {
        case .thinking: return hasLiveAnswer ? .answering : .thinking
        case .paused: return .paused
        default: return .listening
        }
    }

    struct Word {
        var text: String
        var at: Double
        var width: CGFloat
        var points: [CGPoint]
        /// Platsen från textblockets övre vänstra hörn.
        var place = CGPoint.zero
    }
    private struct Bird {
        var x, y: Double
        var vx = 0.0, vy = 0.0
        let u, v, pull, phase, delay: Double
    }

    private(set) var words: [Word] = []
    private var measured: [String: [(text: String, width: CGFloat)]] = [:]
    private var pointCache: [String: [CGPoint]] = [:]
    /// Varje ord ritas en gång till en bild med skugga under diktering.
    private var wordImages: [String: Image] = [:]
    private var measuredWidth: CGFloat = 0
    private var flock: [Bird] = []
    private var began = Date.now
    private var previous = Date.now
    private var level = 0.0
    private var lift = 0.0 // långa dikterade meningar skjuts uppåt så att den sista raden alltid syns
    private var left: (at: Double, to: CGPoint)?
    private var thinkMix = 0.0
    private var answerMix = 0.0
    private var pauseMix = 0.0

    func start(from source: CGPoint, now: Date = .now) {
        words = []
        measured.removeAll()
        pointCache.removeAll()
        wordImages.removeAll()
        left = nil
        lift = 0
        level = 0
        thinkMix = 0
        answerMix = 0
        pauseMix = 0
        began = now
        previous = now
        flock = (0..<Self.birds).map { i in
            let angle = Double.random(in: 0..<(2 * .pi))
            let radius = Double.random(in: 0...1).squareRoot()
            return Bird(
                x: Double(source.x), y: Double(source.y) + .random(in: -13...13),
                u: cos(angle) * radius, v: sin(angle) * radius,
                pull: .random(in: 0.03...0.08), phase: .random(in: 0...6.28), delay: 0.75 * Double(i) / Double(Self.birds))
        }
    }

    /// Dela långa ord vid en teckengräns, bara när vi ritar dem. Talets text är orörd.
    @MainActor private func pieces(_ word: String, available: CGFloat) -> [(text: String, width: CGFloat)] {
        if let result = measured[word] { return result }
        func measure(_ part: String) -> CGFloat {
            ceil((part as NSString).size(withAttributes: [.font: Self.uiFont]).width)
        }
        let wide = measure(word)
        if wide <= available {
            measured[word] = [(word, wide)]
            return [(word, wide)]
        }
        var result: [(text: String, width: CGFloat)] = []
        var part = ""
        for symbol in word {
            let next = part + String(symbol)
            if !part.isEmpty, measure(next) > available {
                result.append((part, min(available, measure(part))))
                part = String(symbol)
            } else { part = next }
        }
        if !part.isEmpty { result.append((part, min(available, measure(part)))) }
        measured[word] = result
        return result
    }

    /// Snabb 1x gråskale-sampling i CoreGraphics i stället för SwiftUI ImageRenderer, så taligenkänning aldrig hackar.
    @MainActor private func samplePoints(for text: String, width: CGFloat) -> [CGPoint] {
        if let cached = pointCache[text] { return cached }
        let w = max(1, Int(ceil(width + 4)))
        let h = max(1, Int(ceil(Self.line)))
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let ctx = CGContext(
                    data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            (text as NSString).draw(at: .zero, withAttributes: [.font: Self.uiFont, .foregroundColor: UIColor.white])
            UIGraphicsPopContext()
            return true
        }
        var ink: [CGPoint] = []
        if drawn {
            for y in stride(from: 0, to: h, by: 2) {
                let row = y * w
                for x in stride(from: 0, to: w, by: 2) where pixels[row + x] > 110 {
                    ink.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
                }
            }
        }
        if ink.isEmpty { ink = [CGPoint(x: width / 2, y: Self.line / 2)] }
        let needed = min(ink.count, Self.writers)
        for i in 0..<needed {
            let index = Int.random(in: i..<ink.count)
            ink.swapAt(i, index)
        }
        let result = Array(ink.prefix(needed))
        if pointCache.count > 120 { pointCache.removeAll() }
        pointCache[text] = result
        return result
    }

    @MainActor private func image(for word: Word) {
        guard wordImages[word.text] == nil else { return }
        let size = CGSize(width: word.width + 2, height: Self.line + 2)
        let picture = UIGraphicsImageRenderer(size: size).image { _ in
            let text = word.text as NSString
            text.draw(at: CGPoint(x: 0, y: 1.5), withAttributes: [.font: Self.uiFont, .foregroundColor: UIColor.black.withAlphaComponent(0.35)])
            text.draw(at: .zero, withAttributes: [.font: Self.uiFont, .foregroundColor: UIColor.white])
        }
        if wordImages.count > 300 { wordImages.removeAll() }
        wordImages[word.text] = Image(uiImage: picture)
    }

    /// Byter ut det som har ändrats och skriver det som är nytt (används vid diktering).
    @MainActor func hear(_ heard: [String], width: CGFloat, now: Date = .now) {
        let available = width - 2 * Self.margin
        guard available > 0 else { return }
        if width != measuredWidth || heard.isEmpty {
            measured.removeAll()
            if heard.isEmpty {
                pointCache.removeAll()
                wordImages.removeAll()
            }
            measuredWidth = width
        }
        if heard.isEmpty { lift = 0 }
        let t = now.timeIntervalSince(began)
        let display = heard.flatMap { pieces($0, available: available) }
        words.removeLast(max(0, words.count - display.count))
        let first = max(0, display.count - 2 * (Self.birds / Self.writers))
        for (i, part) in display.enumerated() {
            let (text, wide) = part
            if i < words.count, words[i].text == text, words[i].width == wide {
                if i < first, !words[i].points.isEmpty { words[i].points = [] }
                continue
            }
            let points = i < first ? [] : samplePoints(for: text, width: wide)
            if i < words.count {
                words[i].text = text
                words[i].width = wide
                words[i].points = points
            } else {
                words.append(Word(text: text, at: max(t + 0.2, (words.last?.at ?? 0) + 0.07), width: wide, points: points))
            }
        }
        let space = (" " as NSString).size(withAttributes: [.font: Self.uiFont]).width
        var x: CGFloat = 0
        var y: CGFloat = 0
        for i in words.indices {
            if x > 0, x + words[i].width > width - 2 * Self.margin {
                x = 0
                y += Self.line
            }
            words[i].place = CGPoint(x: x, y: y)
            x += words[i].width + space
            image(for: words[i])
        }
    }

    private func top(_ size: CGSize) -> CGFloat { size.height * 0.53 }

    /// Var orden står på skärmen. Därifrån krymper de ihop till bubblan.
    func block(in size: CGSize) -> CGRect {
        let wide = words.map { $0.place.x + $0.width }.max() ?? 0
        return CGRect(x: Self.margin, y: top(size) - lift, width: wide, height: (words.last?.place.y ?? 0) + Self.line)
    }

    /// Orden har blivit en bubbla. Flocken flyger ner till raden där Butlern svarar.
    func leave(to point: CGPoint, now: Date = .now) {
        left = (now.timeIntervalSince(began), point)
    }

    private static func smooth(_ value: Double) -> Double {
        let x = min(1, max(0, value))
        return x * x * (3 - 2 * x)
    }
    private static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    /// Ordet som fågeln skriver just nu. Resten av tiden flyger den med flocken.
    private func target(_ bird: Int, _ t: Double) -> Word? {
        let teams = Self.birds / Self.writers
        var index = min(bird / Self.writers, teams - 1)
        let first = max(0, words.count - 2 * teams)
        if index < first { index += (first - index + teams - 1) / teams * teams }
        while index < words.count {
            let e = t - words[index].at
            if e > -0.22, e < 0.42, !words[index].points.isEmpty { return words[index] }
            index += teams
        }
        return nil
    }

    func draw(_ context: inout GraphicsContext, size: CGSize, loudness: Double, birds showBirds: Bool, mode: Mode = .dictation, now: Date) {
        let t = now.timeIntervalSince(began)
        let step = min(2.4, max(0, now.timeIntervalSince(previous)) * 60)
        previous = now
        level = Self.mix(level, loudness, 1 - pow(loudness > level ? 0.6 : 0.86, step))

        let modeRate = 1 - pow(0.91, step)
        thinkMix = Self.mix(thinkMix, mode == .thinking ? 1 : 0, modeRate)
        answerMix = Self.mix(answerMix, mode == .answering ? 1 : 0, modeRate)
        pauseMix = Self.mix(pauseMix, mode == .paused ? 1 : 0, modeRate)

        let gone = left.map { t - $0.at } ?? 0
        if mode == .dictation {
            let room = max(1, floor((size.height * 0.85 - top(size)) / Self.line))
            let lines = (words.last?.place.y ?? 0) / Self.line + 1
            lift = CGFloat(Self.mix(Double(lift), Double(max(0, lines - room) * Self.line), 1 - pow(0.9, step)))
            let origin = CGPoint(x: Self.margin, y: top(size) - CGFloat(lift))
            drawWords(context, origin: origin, t: t, opacity: left == nil ? 1 : 1 - Self.smooth(gone / 0.18))
            guard showBirds else { return }
            drawDictationBirds(&context, size: size, origin: origin, t: t, step: step, gone: gone)
        } else {
            guard showBirds else { return }
            drawCallBirds(&context, size: size, t: t, step: step)
        }
    }

    private func drawCallBirds(_ context: inout GraphicsContext, size: CGSize, t: Double, step: Double) {
        let spread = Self.smooth((t - 0.35) / 0.9)
        let midX = Double(size.width) / 2
        let cy = Double(size.height) * 0.245
        let listenW = Self.mix(60, Double(size.width) * 0.38, spread)
        let ribbonW = Self.mix(60, Double(size.width) * 0.42, spread)
        let pauseW = 68.0
        let listenWeight = max(0, 1 - thinkMix - answerMix - pauseMix)
        let totalWeight = max(0.0001, listenWeight + thinkMix + answerMix + pauseMix)

        let listenCx = midX + sin(t * 1.2) * 20 * (1 - level)
        let turn = cos(t * 0.8) * 0.12 * (1 - level)
        let (cosine, sine) = (cos(turn), sin(turn))
        let grow = 1 + level * 0.1
        let tall = 1 + level * 0.85
        let wave = level * 44

        let pulse = 1 + sin(t * 4.2) * 0.08
        let swirlRx = 62.0 * pulse
        let swirlRy = 42.0 * pulse

        let dragIdle = pow(0.8, step)
        let dragVoice = pow(0.74, step)
        let dragThink = pow(0.76, step)
        let activeVoice = level > 0.05
        let voicePull = activeVoice ? level * 0.09 : 0

        var path = Path()
        for i in flock.indices {
            var b = flock[i]
            if t < b.delay { continue }

            // Lyssnar: följer rösten i mjuka vågor.
            let a = b.u * listenW * grow
            let body = b.v * 25 * (1.05 - abs(b.u) * 0.3) * tall
            let slow = sin(b.u * 3 + t * 2.1) * 14
            let voice = sin(b.u * 10 - t * 12 + b.v) * wave * (1 - b.u * b.u)
            let d = body + slow + voice
            let lx = listenCx + a * cosine - d * sine + sin(t * 2 + b.phase) * 2.2
            let ly = cy + a * sine + d * cosine + cos(t * 2.3 + b.phase) * 2.0

            // Tänker: tät, livlig virvel medan Butlern arbetar.
            let r = hypot(b.u, b.v)
            let spin = atan2(b.v, b.u) + t * 3.1 + (1 - r) * 2.2
            let tx = midX + cos(spin) * r * swirlRx + sin(t * 3.6 + b.phase) * 2.8
            let ty = cy + sin(spin) * r * swirlRy + cos(t * 3.2 + b.phase) * 2.4

            // Svarar: lugnt, brett band över texten.
            let ax = midX + b.u * ribbonW + sin(t * 1.4 + b.phase) * 2.0
            let ay = cy + b.v * 15 * (1 - abs(b.u) * 0.35) + sin(b.u * 2.8 - t * 2.4) * 12

            // Pausat: samlad, stillsam molnform.
            let px = midX + b.u * pauseW + sin(t * 0.9 + b.phase) * 1.5
            let py = cy + b.v * 18 + cos(t * 0.8 + b.phase) * 1.5

            let x = (lx * listenWeight + tx * thinkMix + ax * answerMix + px * pauseMix) / totalWeight
            let y = (ly * listenWeight + ty * thinkMix + ay * answerMix + py * pauseMix) / totalWeight

            let pull = b.pull + voicePull * listenWeight + thinkMix * 0.06
            let baseDrag = (activeVoice && listenWeight > 0.4) ? dragVoice : dragIdle
            let drag = Self.mix(baseDrag, dragThink, thinkMix)

            b.vx = b.vx * drag + (x - b.x) * pull * step
            b.vy = b.vy * drag + (y - b.y) * pull * step
            b.x += b.vx * step
            b.y += b.vy * step
            flock[i] = b

            let speed = max(0.001, (b.vx * b.vx + b.vy * b.vy).squareRoot())
            let tail = min(4.2, 0.2 + speed * 0.82) / speed
            path.move(to: CGPoint(x: b.x, y: b.y))
            path.addLine(to: CGPoint(x: b.x - b.vx * tail - 0.01, y: b.y - b.vy * tail))
        }
        var sky = context
        sky.opacity = Self.mix(1.0, 0.58, pauseMix)
        sky.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func drawDictationBirds(_ context: inout GraphicsContext, size: CGSize, origin: CGPoint, t: Double, step: Double, gone: Double) {
        let spread = Self.smooth((t - 0.5) / 1.1)
        var cx = Double(size.width) / 2 + sin(t * 1.3) * 22 * (1 - level)
        var cy = Double(size.height) * 0.325
        var w = Self.mix(60, Double(size.width) * 0.39, spread)
        var h = Self.mix(20, 27, spread)
        var opacity = 1.0
        if let left {
            let k = Self.smooth(gone / 0.8)
            cx = Self.mix(cx, Double(left.to.x), k)
            cy = Self.mix(cy, Double(left.to.y), k)
            w = Self.mix(w, 13, k)
            h = Self.mix(h, 13, k)
            opacity = 1 - Self.smooth((gone - 0.85) / 0.35)
        }
        guard opacity > 0 else { return }
        let turn = cos(t * 0.8) * 0.12 * (1 - level)
        let (cosine, sine) = (cos(turn), sin(turn))
        let grow = 1 + level * 0.1
        let tall = 1 + level * 0.9
        let wave = level * 46

        let dragIdle = pow(0.8, step)
        let dragVoice = pow(0.74, step)
        let dragWord = pow(0.62, step)
        let activeVoice = level > 0.05
        let voicePull = activeVoice ? level * 0.09 : 0

        var path = Path()
        for i in flock.indices {
            var b = flock[i]
            if t < b.delay { continue }
            var x: Double
            var y: Double
            var pull = b.pull
            let drag: Double
            if left == nil, let word = target(i, t) {
                let point = word.points[i % word.points.count]
                x = Double(origin.x + word.place.x + point.x)
                y = Double(origin.y + word.place.y + point.y)
                pull = 0.17
                drag = dragWord
            } else {
                let a = b.u * w * grow
                let body = b.v * h * (1.05 - abs(b.u) * 0.3) * tall
                let slow = sin(b.u * 3 + t * 2.1) * h * 0.55
                let voice = sin(b.u * 10 - t * 12 + b.v) * wave * (1 - b.u * b.u)
                let d = body + slow + voice
                x = cx + a * cosine - d * sine + sin(t * 2 + b.phase) * 2.4
                y = cy + a * sine + d * cosine + cos(t * 2.3 + b.phase) * 2.2
                if activeVoice {
                    pull += voicePull
                    drag = dragVoice
                } else {
                    drag = dragIdle
                }
            }
            b.vx = b.vx * drag + (x - b.x) * pull * step
            b.vy = b.vy * drag + (y - b.y) * pull * step
            b.x += b.vx * step
            b.y += b.vy * step
            flock[i] = b
            let speed = max(0.001, (b.vx * b.vx + b.vy * b.vy).squareRoot())
            let tail = min(4, 0.2 + speed * 0.8) / speed
            path.move(to: CGPoint(x: b.x, y: b.y))
            path.addLine(to: CGPoint(x: b.x - b.vx * tail - 0.01, y: b.y - b.vy * tail))
        }
        var sky = context
        sky.opacity = opacity
        sky.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func drawWords(_ context: GraphicsContext, origin: CGPoint, t: Double, opacity: Double) {
        guard opacity > 0 else { return }
        var ink = context
        for word in words.reversed() {
            let y = origin.y + word.place.y
            if word.place.y < CGFloat(lift) - 60 { break }
            let high = Self.smooth(Double(y - origin.y - CGFloat(lift) + 60) / 40)
            let shown = Self.smooth((t - word.at - 0.12) / 0.28) * opacity * high
            guard shown > 0 else { continue }
            let pos = CGPoint(x: origin.x + word.place.x, y: y)
            ink.opacity = shown
            if let picture = wordImages[word.text] {
                ink.draw(picture, at: pos, anchor: .topLeading)
            } else {
                ink.draw(Text(word.text).font(Self.font).foregroundStyle(.white), at: pos, anchor: .topLeading)
            }
        }
    }
}

/// Röstläget: i samtal svävar flocken fritt ovanför en mjuk, skrollbar dialog; vid diktering skriver den orden.
struct VoiceView: View {
    let chat: ChatModel
    let voice: Voice
    /// Raden ovanför skrivfältet där chattens flock tar över.
    let next: CGPoint
    @State private var flock = VoiceFlock()
    @State private var callScroll = ScrollPosition(edge: .bottom)
    @State private var callNewest = true
    @State private var copiedToast = false
    @State private var toastTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    static func statusText(state: Voice.State, doing: String?, hasLiveAnswer: Bool, note: String?) -> String {
        switch state {
        case .connecting: return "Gör dig redo"
        case .listening: return "Lyssnar"
        case .thinking:
            if hasLiveAnswer { return "Svarar" }
            if let doing, !doing.isEmpty { return "\(doing)…" }
            return "Tänker"
        case .paused: return note ?? "Pausat"
        default: return "Butlern"
        }
    }

    private var callStatus: String {
        Self.statusText(state: voice.state, doing: voice.callDoing, hasLiveAnswer: !voice.liveAnswer.isEmpty, note: voice.callNote)
    }

    private var hasCallContent: Bool {
        !voice.callHistory.isEmpty || voice.liveQuestion != nil || !voice.liveAnswer.isEmpty || !voice.words.isEmpty
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            backgroundFlock

            if voice.inCall {
                callInterface
                    .onAppear { voice.callVisible(true) }
                    .onDisappear {
                        toastTask?.cancel()
                        voice.callVisible(false)
                    }
            } else if voice.state == .listening {
                controls.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: voice.state)
    }

    private var backgroundFlock: some View {
        GeometryReader { space in
            TimelineView(.animation(minimumInterval: still ? 1.0 / 15 : nil, paused: phase != .active)) { timeline in
                Canvas { context, size in
                    let mode = VoiceFlock.mode(inCall: voice.inCall, state: voice.state, hasLiveAnswer: !voice.liveAnswer.isEmpty)
                    flock.draw(&context, size: size, loudness: voice.level.value, birds: !still, mode: mode, now: timeline.date)
                }
            }
            .onAppear {
                // Action button sitter på vänster sida, knappt en femtedel ner.
                flock.start(from: voice.source ?? CGPoint(x: -8, y: space.size.height * 0.185))
                if !voice.inCall { flock.hear(voice.shown, width: space.size.width) }
            }
            .onChange(of: voice.shown) {
                guard !voice.inCall else { return }
                flock.hear(voice.shown, width: space.size.width)
            }
            .onChange(of: space.size.width) {
                guard !voice.inCall else { return }
                flock.hear(voice.shown, width: space.size.width)
            }
            .onChange(of: voice.state) {
                guard voice.state == .sent else { return }
                if let id = voice.project {
                    chat.code.dictate(voice.text, to: id)
                    voice.close()
                    return
                }
                guard chat.sendDictation(voice.text, into: voice.destination, spoken: flock.block(in: space.size)) else {
                    voice.close()
                    return
                }
                flock.leave(to: next)
                Task {
                    try? await Task.sleep(for: .seconds(1.3))
                    voice.close()
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(voice.inCall)
        .accessibilityLabel(voice.inCall ? "" : (voice.shown.isEmpty ? "Lyssnar" : voice.shown.joined(separator: " ")))
    }

    private var callInterface: some View {
        GeometryReader { space in
            let skyGap = max(96, min(155, space.size.height * 0.165))
            VStack(spacing: 0) {
                callHeader
                Color.clear.frame(height: skyGap)
                callTranscript
                callBottomControls
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var callHeader: some View {
        VStack(spacing: 6) {
            ZStack {
                Text("Butlern")
                    .font(.system(size: 26, design: .serif))
                    .frame(maxWidth: .infinity)

                if voice.savedChatId != nil {
                    HStack {
                        Spacer()
                        Button {
                            Haptics.tap()
                            voice.hangUp(openChat: true)
                        } label: {
                            Label("Chatt", systemImage: "bubble.left")
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 12)
                                .frame(height: 34)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .accessibilityLabel("Öppna chatt")
                    }
                }
            }

            Text(callStatus)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.86))
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.2), value: callStatus)
                .accessibilityIdentifier("samtalsstatus")

            if voice.state == .paused {
                Button(voice.retryQuestion != nil ? "Försök igen" : "Fortsätt") {
                    if voice.retryQuestion != nil { voice.retryCall() }
                    else { voice.resumeCall() }
                }
                .buttonStyle(CardButton())
                .padding(.top, 2)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 5)
        .padding(.horizontal, 22)
        .padding(.top, 14)
    }

    private var callTranscript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(voice.callHistory) { turn in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(turn.question)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white.opacity(0.56))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(turn.answer)
                            .font(.system(size: 26, design: .serif))
                            .foregroundStyle(.white)
                            .lineSpacing(5)
                            .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
                            .fixedSize(horizontal: false, vertical: true)
                            .contextMenu {
                                Button("Kopiera", systemImage: "doc.on.doc") { copyText(turn.answer) }
                            }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let question = voice.liveQuestion {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(question)
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white.opacity(0.56))
                            .fixedSize(horizontal: false, vertical: true)
                        if !voice.liveAnswer.isEmpty {
                            Text(voice.liveAnswer)
                                .font(.system(size: 26, design: .serif))
                                .foregroundStyle(.white)
                                .lineSpacing(5)
                                .shadow(color: .black.opacity(0.32), radius: 3, y: 1.5)
                                .fixedSize(horizontal: false, vertical: true)
                                .contextMenu {
                                    Button("Kopiera", systemImage: "doc.on.doc") { copyText(voice.liveAnswer) }
                                }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !voice.words.isEmpty {
                    Text(voice.text)
                        .font(.system(size: 23, design: .serif))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineSpacing(4)
                        .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Color.clear.frame(height: 8)
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 18)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($callScroll)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Reading.self, of: { geometry in
            let bottom = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
            let length = geometry.contentSize.height
            return Reading(length: length, distance: length - bottom, height: geometry.containerSize.height)
        }, action: { before, now in
            if before.length == now.length && abs(before.height - now.height) < 1 {
                callNewest = now.newest
            }
        })
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.08),
                    .init(color: .black, location: 0.92),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .top) {
            if copiedToast {
                Label("Kopierat", systemImage: "checkmark")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !callNewest && hasCallContent {
                Button {
                    callNewest = true
                    scrollCallToBottom(animated: true)
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(.trailing, 20)
                .padding(.bottom, 12)
                .accessibilityLabel("Hoppa till senaste")
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .onChange(of: voice.liveAnswer) {
            if callNewest { scrollCallToBottom(animated: false) }
        }
        .onChange(of: voice.callHistory.count) {
            if callNewest { scrollCallToBottom(animated: true) }
        }
        .onChange(of: voice.liveQuestion) {
            if voice.liveQuestion != nil {
                callNewest = true
                scrollCallToBottom(animated: true)
            }
        }
        .onChange(of: voice.words) {
            if !voice.words.isEmpty, callNewest {
                scrollCallToBottom(animated: false)
            }
        }
    }

    private var callBottomControls: some View {
        Button { voice.hangUp() } label: {
            Image(systemName: "phone.down.fill")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 66, height: 66)
                .background(Color(red: 0.84, green: 0.2, blue: 0.22), in: .circle)
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
        .accessibilityLabel("Lägg på")
        .padding(.top, 10)
        .padding(.bottom, 36)
    }

    private func scrollCallToBottom(animated: Bool) {
        if animated && !still {
            withAnimation(.smooth(duration: 0.24)) {
                callScroll.scrollTo(edge: .bottom)
            }
        } else {
            callScroll.scrollTo(edge: .bottom)
        }
    }

    private func copyText(_ value: String) {
        UIPasteboard.general.string = value
        Haptics.tap()
        toastTask?.cancel()
        withAnimation(.smooth(duration: 0.2)) { copiedToast = true }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { copiedToast = false }
        }
    }

    private var controls: some View {
        HStack {
            Button("Avbryt") { voice.cancel() }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 50)
                .glassEffect(.regular.interactive(), in: .capsule)
            Spacer()
            Button(voice.project == nil ? "Skicka" : "Lägg i skrivfältet", systemImage: voice.project == nil ? "arrow.up" : "checkmark") { voice.finish() }
                .labelStyle(.iconOnly)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 50, height: 50)
                .background(.white, in: .circle)
                .opacity(voice.words.isEmpty ? 0.5 : 1)
                .disabled(voice.words.isEmpty)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }
}
