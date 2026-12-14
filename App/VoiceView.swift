import SwiftUI
import UIKit

/// Flocken när Max pratar. Den flyger ut ur knappen, rör sig efter rösten och skriver orden han säger.
final class VoiceFlock {
    static let birds = 560
    static let writers = 44 // så många fåglar skriver varje ord
    static let margin: CGFloat = 28
    static let font = Font.system(size: 30, design: .serif)
    static let line: CGFloat = 42
    private static let uiFont: UIFont = {
        let plain = UIFont.systemFont(ofSize: 30)
        return plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 30) } ?? plain
    }()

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
    private var measuredWidth: CGFloat = 0
    private var flock: [Bird] = []
    private var began = Date.now
    private var previous = Date.now
    private var level = 0.0
    private var lift = 0.0 // långa meningar skjuts uppåt så att den sista raden alltid syns
    private var left: (at: Double, to: CGPoint)?

    func start(from source: CGPoint, now: Date = .now) {
        words = []
        measured.removeAll()
        pointCache.removeAll()
        left = nil
        lift = 0
        level = 0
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

    /// Byter ut det som har ändrats och skriver det som är nytt.
    @MainActor func hear(_ heard: [String], width: CGFloat, now: Date = .now) {
        let available = width - 2 * Self.margin
        guard available > 0 else { return }
        if width != measuredWidth || heard.isEmpty {
            measured.removeAll()
            if heard.isEmpty { pointCache.removeAll() }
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
        // Bara de senaste orden kan vara på gång.
        let first = max(0, words.count - 2 * teams)
        if index < first { index += (first - index + teams - 1) / teams * teams }
        while index < words.count {
            let e = t - words[index].at
            if e > -0.22, e < 0.42, !words[index].points.isEmpty { return words[index] }
            index += teams
        }
        return nil
    }

    func draw(_ context: inout GraphicsContext, size: CGSize, loudness: Double, birds showBirds: Bool, now: Date) {
        let t = now.timeIntervalSince(began)
        let step = min(2.4, max(0, now.timeIntervalSince(previous)) * 60)
        previous = now
        level = Self.mix(level, loudness, 1 - pow(loudness > level ? 0.6 : 0.86, step))

        let room = max(1, floor((size.height * 0.85 - top(size)) / Self.line))
        let lines = (words.last?.place.y ?? 0) / Self.line + 1
        lift = CGFloat(Self.mix(Double(lift), Double(max(0, lines - room) * Self.line), 1 - pow(0.9, step)))
        let origin = CGPoint(x: Self.margin, y: top(size) - CGFloat(lift))
        let gone = left.map { t - $0.at } ?? 0

        drawWords(context, origin: origin, t: t, opacity: left == nil ? 1 : 1 - Self.smooth(gone / 0.18))
        guard showBirds else { return }

        // Flocken: bred och vågig när Max pratar, samlad när han är tyst.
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
        var shadow = context
        var ink = context
        for word in words.reversed() {
            let y = origin.y + word.place.y
            // Rader som har skjutits upp i flocken tonas bort.
            if word.place.y < CGFloat(lift) - 60 { break }
            let high = Self.smooth(Double(y - origin.y - CGFloat(lift) + 60) / 40)
            let shown = Self.smooth((t - word.at - 0.12) / 0.28) * opacity * high
            guard shown > 0 else { continue }
            let pos = CGPoint(x: origin.x + word.place.x, y: y)
            shadow.opacity = shown * 0.35
            shadow.draw(Text(word.text).font(Self.font).foregroundStyle(.black), at: CGPoint(x: pos.x, y: pos.y + 1.5), anchor: .topLeading)
            ink.opacity = shown
            ink.draw(Text(word.text).font(Self.font).foregroundStyle(.white), at: pos, anchor: .topLeading)
        }
    }
}

/// Röstläget: hela skärmen är flocken och orden.
struct VoiceView: View {
    let chat: ChatModel
    let voice: Voice
    /// Raden ovanför skrivfältet där chattens flock tar över.
    let next: CGPoint
    @State private var flock = VoiceFlock()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { space in
                TimelineView(.animation(minimumInterval: still ? 1.0 / 15 : nil, paused: phase != .active)) { timeline in
                    Canvas { context, size in
                        flock.draw(&context, size: size, loudness: voice.level.value, birds: !still, now: timeline.date)
                    }
                }
                .onAppear {
                    // Action button sitter på vänster sida, knappt en femtedel ner.
                    flock.start(from: voice.source ?? CGPoint(x: -8, y: space.size.height * 0.185))
                    flock.hear(voice.words, width: space.size.width)
                }
                .onChange(of: voice.words) { flock.hear(voice.words, width: space.size.width) }
                .onChange(of: space.size.width) { flock.hear(voice.words, width: space.size.width) }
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
            .accessibilityElement()
            .accessibilityLabel(voice.words.isEmpty ? (voice.inCall ? callStatus : "Lyssnar") : voice.text)

            if voice.inCall {
                callControls
                    .onAppear { voice.callVisible(true) }
                    .onDisappear { voice.callVisible(false) }
            } else if voice.state == .listening { controls.transition(.opacity) }
        }
        .animation(.smooth(duration: 0.25), value: voice.state)
    }

    private var callStatus: String {
        switch voice.state {
        case .connecting: "Gör dig redo"
        case .listening: "Lyssnar"
        case .thinking: "Tänker"
        case .speaking: voice.phoneSpeaking ? "Svarar med telefonens röst" : "Svarar"
        case .paused: voice.callNote ?? "Pausat"
        default: "Butlern"
        }
    }

    private var callControls: some View {
        VStack(spacing: 8) {
            Text("Butlern")
                .font(.system(size: 26, design: .serif))
            Text(callStatus)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .accessibilityIdentifier("samtalsstatus")
            if voice.state == .paused, voice.retryQuestion != nil {
                Button("Försök igen") { voice.retryCall() }
                    .buttonStyle(CardButton())
            }
            Spacer()
            HStack(spacing: 22) {
                Menu {
                    ForEach(CallVoice.allCases) { option in
                        Button {
                            voice.callVoice = option
                            Haptics.tap()
                        } label: {
                            if voice.callVoice == option {
                                Label(option.label, systemImage: "checkmark")
                            } else {
                                Text(option.label)
                            }
                        }
                    }
                    Divider()
                    Text("AI-rösterna är gratis och läser upp Butlerns svar med naturligt svenskt tal.")
                } label: {
                    Image(systemName: "waveform").frame(width: 50, height: 50)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Välj röst")

                Button { voice.hangUp() } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.title2)
                        .frame(width: 66, height: 66)
                        .background(Color(red: 0.84, green: 0.2, blue: 0.22), in: .circle)
                }
                .accessibilityLabel("Lägg på")

                Button {
                    if voice.state == .paused || voice.state == .speaking { voice.resumeCall() }
                    else { voice.pauseCall() }
                } label: {
                    Image(systemName: voice.state == .paused || voice.state == .speaking ? "mic.fill" : "pause.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 50, height: 50)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(voice.state == .speaking ? "Avbryt svaret och prata" : voice.state == .paused ? "Fortsätt samtalet" : "Pausa samtalet")
            }
            .font(.title3)
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 5)
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 40)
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
