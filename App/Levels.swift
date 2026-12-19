import SwiftUI

/// Hur mycket kraft ett svar får. Butlern väljer själv bolag inom nivån och byter mellan chattarna.
enum ChatLevel: String, CaseIterable, Codable, Identifiable {
    case bris, vind, storm

    var id: String { rawValue }
    var name: String {
        switch self {
        case .bris: "Bris"
        case .vind: "Vind"
        case .storm: "Storm"
        }
    }
    var note: String {
        switch self {
        case .bris: "Snabbast, för enkla frågor"
        case .vind: "Bra på det mesta"
        case .storm: "Starkast, tar längre tid"
        }
    }

    private static let key = "nivå"
    /// Nivån som Max valde senast. Första gången blir det Vind.
    static var latest: ChatLevel {
        get { UserDefaults.standard.string(forKey: key).flatMap(ChatLevel.init) ?? .vind }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

/// En, två eller tre vindstreck.
struct WindSign: Shape {
    let strength: Int

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 17
        let lines: [(start: CGFloat, y: CGFloat, step: CGFloat)] = switch strength {
        case 1: [(1, 7.5, 7.2)]
        case 2: [(1, 5.4, 7.2), (1, 9.6, 7.2)]
        default: [(1, 7.5, 7.2), (1, 3.4, 7.2), (4, 11.6, 5.5)]
        }
        return Path { path in
            for line in lines {
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit) }
                path.move(to: point(line.start, line.y))
                path.addQuadCurve(to: point(line.start + line.step, line.y), control: point(line.start + line.step / 2, line.y - 2.8))
                path.addQuadCurve(to: point(line.start + 2 * line.step, line.y), control: point(line.start + line.step * 1.5, line.y + 2.8))
            }
        }
    }
}

/// Virvelmärke för Orkan — tre svepande vindarmar runt ögat.
struct CycloneSign: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let r = min(rect.width, rect.height) * 0.44
        return Path { path in
            path.addEllipse(in: CGRect(x: cx - r * 0.24, y: cy - r * 0.24, width: r * 0.48, height: r * 0.48))
            for i in 0..<3 {
                let base = Double(i) * (2.0 * .pi / 3.0)
                let start = CGPoint(x: cx + CGFloat(cos(base)) * r * 0.34, y: cy + CGFloat(sin(base)) * r * 0.34)
                let ctrl = CGPoint(x: cx + CGFloat(cos(base + 0.58)) * r * 1.12, y: cy + CGFloat(sin(base + 0.58)) * r * 1.12)
                let end = CGPoint(x: cx + CGFloat(cos(base + 1.38)) * r * 0.96, y: cy + CGFloat(sin(base + 1.38)) * r * 0.96)
                path.move(to: start)
                path.addQuadCurve(to: end, control: ctrl)
            }
        }
    }
}

/// De tre nivåerna, precis ovanför skrivfältet när tangentbordet är uppe.
/// I chatten kan man dra Storm vidare åt höger för att släppa loss Orkan (flera AI tillsammans).
struct LevelRow: View {
    let chosen: ChatLevel
    let choose: (ChatLevel) -> Void
    var orkan: Bool = false
    var allowOrkan: Bool = false
    var onOrkan: ((Bool) -> Void)? = nil
    var onEditOrkan: (() -> Void)? = nil
    var onPull: ((CGFloat) -> Void)? = nil

    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pull: CGFloat = 0
    @State private var pullStage = 0
    @State private var hintPulse = false

    static func orkanPullProgress(translation: CGSize) -> CGFloat {
        guard translation.width > 10, abs(translation.width) > abs(translation.height) * 0.8 else { return 0 }
        return min(1, max(0, (translation.width - 10) / 68))
    }

    static func orkanShouldTrigger(translation: CGSize, predicted: CGSize) -> Bool {
        if orkanPullProgress(translation: translation) >= 0.82 { return true }
        return translation.width >= 38 && predicted.width >= 95 && abs(translation.width) > abs(translation.height) * 0.8
    }

    static func orkanStage(for progress: CGFloat) -> Int {
        if progress >= 0.90 { return 4 }
        if progress >= 0.72 { return 3 }
        if progress >= 0.48 { return 2 }
        if progress >= 0.22 { return 1 }
        return 0
    }

    var body: some View {
        Group {
            if allowOrkan && orkan {
                activeOrkanPill
                    .transition(still ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            } else {
                levelTabs
                    .transition(still ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .animation(still ? nil : .spring(duration: 0.36, bounce: 0.22), value: orkan)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: chosen)
        .onChange(of: allowOrkan) { if !allowOrkan { resetPull() } }
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                hintPulse = true
            }
        }
    }

    private var levelTabs: some View {
        HStack(spacing: 0) {
            ForEach(ChatLevel.allCases) { level in
                levelButton(level)
            }
            if allowOrkan && pull > 0.02 {
                orkanPeek
            }
        }
        .padding(.horizontal, 3)
        .frost(Capsule(), white: 0.45)
        .overlay {
            if pull > 0.04 {
                let p = Double(pull)
                Capsule().stroke(
                    LinearGradient(
                        colors: [.cyan.opacity(p * 0.9), .white.opacity(p * 0.95), .orange.opacity(p * 0.85)],
                        startPoint: .leading, endPoint: .trailing
                    ),
                    lineWidth: 1.4
                )
                .shadow(color: .cyan.opacity(p * 0.65), radius: 6)
                .allowsHitTesting(false)
            }
        }
        .offset(x: pull * 10 + (still ? 0 : CGFloat(sin(Double(pull) * 44)) * pull * 1.5))
        .highPriorityGesture(orkanDrag, isEnabled: allowOrkan && !orkan)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nivå")
    }

    @ViewBuilder
    private func levelButton(_ level: ChatLevel) -> some View {
        let selected = level == chosen
        let showHint = allowOrkan && level == .storm && selected && pull < 0.05
        Button {
            withAnimation(still ? nil : .snappy(duration: 0.28)) { choose(level) }
        } label: {
            HStack(spacing: 7) {
                WindSign(strength: (ChatLevel.allCases.firstIndex(of: level) ?? 0) + 1)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 17, height: 15)
                Text(level.name).font(.subheadline.weight(.semibold))
                if showHint {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .opacity(0.55)
                        .offset(x: still ? 0 : (hintPulse ? 2.5 : 0))
                }
            }
            .foregroundStyle(selected ? .white : Color.ink.opacity(0.86))
            .padding(.leading, 12)
            .padding(.trailing, showHint ? 11 : 15)
            .frame(height: 38)
            .background { if selected { Capsule().fill(Color.ink).matchedGeometryEffect(id: "vald", in: glass) } }
            .frame(height: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(level.name)
        .accessibilityHint(allowOrkan && level == .storm ? "\(level.note). Dra åt höger för Orkan." : level.note)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .orkanAction(enabled: allowOrkan && level == .storm) { igniteOrkan() }
    }

    private var orkanPeek: some View {
        let ready = pull >= 0.82
        return HStack(spacing: 6) {
            CycloneSign()
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 16, height: 16)
                .rotationEffect(.degrees(Double(pull) * 360))
            Text("Orkan")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(ready ? .white : .white.opacity(0.9))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background {
            Capsule().fill(
                LinearGradient(
                    colors: ready
                        ? [Color(red: 0.06, green: 0.34, blue: 0.54), Color(red: 0.12, green: 0.16, blue: 0.28)]
                        : [Color.ink.opacity(0.78), Color.ink.opacity(0.58)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        .frame(width: max(0, pull * 96), alignment: .leading)
        .clipped()
        .opacity(min(1, Double(pull) * 1.5))
        .padding(.trailing, pull > 0.1 ? 2 : 0)
    }

    private var activeOrkanPill: some View {
        HStack(spacing: 0) {
            Button { onEditOrkan?() } label: {
                HStack(spacing: 8) {
                    OrkanSpinner(still: still)
                        .frame(width: 17, height: 17)
                    Text("Orkan")
                        .font(.subheadline.weight(.semibold))
                    Text("· Alla AI")
                        .font(.caption.weight(.medium))
                        .opacity(0.72)
                }
                .foregroundStyle(.white)
                .padding(.leading, 15)
                .padding(.trailing, 8)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Orkan")
            .accessibilityHint("Flera AI-modeller samarbetar. Tryck för att välja modeller eller bottar.")

            Button {
                Haptics.landed()
                withAnimation(still ? nil : .snappy(duration: 0.28)) { onOrkan?(false) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.white.opacity(0.16)))
                    .frame(width: 40, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stäng av Orkan")
        }
        .background {
            Capsule().fill(
                LinearGradient(
                    colors: [Color(red: 0.08, green: 0.14, blue: 0.24), Color(red: 0.06, green: 0.22, blue: 0.34)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        .overlay {
            Capsule().stroke(
                LinearGradient(
                    colors: [.cyan.opacity(0.85), .white.opacity(0.9), .orange.opacity(0.75)],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                lineWidth: 1.4
            )
            .allowsHitTesting(false)
        }
        .shadow(color: .cyan.opacity(0.45), radius: 8, y: 2)
    }

    private var orkanDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let progress = Self.orkanPullProgress(translation: value.translation)
                if progress > 0.12 && chosen != .storm {
                    withAnimation(still ? nil : .snappy(duration: 0.2)) { choose(.storm) }
                }
                pull = progress
                onPull?(progress)
                let stage = Self.orkanStage(for: progress)
                if stage > pullStage {
                    pullStage = stage
                    Haptics.orkanPull(stage: stage)
                } else if stage < pullStage {
                    pullStage = stage
                }
            }
            .onEnded { value in
                if Self.orkanShouldTrigger(translation: value.translation, predicted: value.predictedEndTranslation) {
                    igniteOrkan()
                } else {
                    withAnimation(still ? nil : .spring(duration: 0.35, bounce: 0.25)) {
                        resetPull()
                    }
                }
            }
    }

    private func igniteOrkan() {
        resetPull()
        Haptics.orkanBurst()
        withAnimation(still ? nil : .spring(duration: 0.38, bounce: 0.24)) {
            if chosen != .storm { choose(.storm) }
            onOrkan?(true)
        }
    }

    private func resetPull() {
        pull = 0
        pullStage = 0
        onPull?(0)
    }
}

/// Sakta snurrande virvelsymbol inuti den aktiva Orkan-kapseln.
private struct OrkanSpinner: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let angle = still ? 0.0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.0) * 120.0
            CycloneSign()
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(angle))
        }
    }
}

/// Vindbyar över hela skärmen medan man drar in i Orkan och när Orkan slår till.
struct OrkanGustView: View {
    let burst: Date?
    let previewPull: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still

    private static let burstDuration: Double = 1.38

    var body: some View {
        if burst != nil || previewPull > 0.04 {
            if still {
                reducedMotionFlash
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
                    Canvas { ctx, size in
                        drawWind(in: &ctx, size: size, now: timeline.date)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private var reducedMotionFlash: some View {
        let strength = burst != nil ? 0.32 : Double(previewPull) * 0.22
        return LinearGradient(
            colors: [.cyan.opacity(strength), .clear, .orange.opacity(strength * 0.7)],
            startPoint: .leading,
            endPoint: .trailing
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawWind(in ctx: inout GraphicsContext, size: CGSize, now: Date) {
        let t = now.timeIntervalSinceReferenceDate
        let width = Double(size.width)
        let height = Double(size.height)
        guard width > 0, height > 0 else { return }

        // 1. Förhandsvind som ökar ju längre man drar Storm åt höger.
        if previewPull > 0.04 {
            let p = Double(previewPull)
            for i in 0..<16 {
                let seed = Double(i) * 1.6180339
                let speed = 1.2 + (seed.truncatingRemainder(dividingBy: 0.9)) + p * 1.1
                let phase = (t * speed + seed).truncatingRemainder(dividingBy: 1.0)
                let y = height * (0.34 + 0.62 * fract(seed * 3.7))
                let len = width * (0.14 + 0.18 * p)
                let x = -len + (width + len * 2) * phase
                let arc = sin(phase * .pi) * 14.0 * p
                var path = Path()
                path.move(to: CGPoint(x: x - len, y: y + arc * 0.4))
                path.addQuadCurve(
                    to: CGPoint(x: x, y: y - arc * 0.6),
                    control: CGPoint(x: x - len * 0.45, y: y - arc)
                )
                let alpha = sin(phase * .pi) * p * 0.55
                let tint: Color = i.isMultiple(of: 3) ? .cyan : .white
                ctx.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [.clear, tint.opacity(alpha), .clear]),
                        startPoint: CGPoint(x: x - len, y: y),
                        endPoint: CGPoint(x: x, y: y)
                    ),
                    style: StrokeStyle(lineWidth: CGFloat(1.2 + p * 1.6), lineCap: .round)
                )
            }
        }

        // 2. Full orkanby när Orkan slår till.
        guard let burst else { return }
        let age = now.timeIntervalSince(burst)
        guard age >= 0, age < Self.burstDuration else { return }

        let front = min(1.0, age / 0.52)
        let washAlpha = sin(min(1.0, age / 0.72) * .pi) * 0.22
        if washAlpha > 0.005 {
            let sweepX = width * (-0.35 + front * 1.75)
            let band = width * 0.62
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            ctx.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(colors: [.clear, .cyan.opacity(washAlpha * 0.8), .white.opacity(washAlpha), .orange.opacity(washAlpha * 0.45), .clear]),
                    startPoint: CGPoint(x: sweepX - band, y: height * 0.65),
                    endPoint: CGPoint(x: sweepX + band, y: height * 0.35)
                )
            )
        }

        // Svepande vindband tvärs över skärmen.
        for i in 0..<44 {
            let h1 = fract(sin(Double(i + 1) * 12.9898) * 43758.5453)
            let h2 = fract(sin(Double(i + 1) * 78.233) * 19341.1234)
            let h3 = fract(sin(Double(i + 1) * 39.425) * 28419.7131)
            let delay = h1 * 0.42
            let dur = 0.44 + h2 * 0.34
            let u = (age - delay) / dur
            guard u > 0, u < 1 else { continue }

            let ease = 1.0 - pow(1.0 - u, 2.2)
            let baseY = height * (0.06 + 0.90 * h3)
            let lift = (0.5 - h2) * 70.0
            let len = width * (0.28 + h1 * 0.34)
            let headX = -len * 0.3 + (width + len * 1.45) * ease
            let tailX = headX - len
            let midX = (headX + tailX) * 0.5
            let wave = sin(u * .pi * 2.2 + h1 * 6.0) * (16.0 + h2 * 22.0)

            var path = Path()
            path.move(to: CGPoint(x: tailX, y: baseY + lift * 0.2))
            path.addCurve(
                to: CGPoint(x: headX, y: baseY - lift * 0.65),
                control1: CGPoint(x: tailX + len * 0.33, y: baseY - wave),
                control2: CGPoint(x: midX + len * 0.18, y: baseY + wave * 0.85 - lift * 0.35)
            )

            let env = sin(u * .pi)
            let opacity = env * (0.36 + h2 * 0.52)
            let color: Color = i.isMultiple(of: 5) ? .orange : (i.isMultiple(of: 2) ? .cyan : .white)
            let lineWidth = 1.1 + h1 * 2.8
            ctx.stroke(
                path,
                with: .linearGradient(
                    Gradient(colors: [.clear, color.opacity(opacity * 0.85), .white.opacity(opacity), .clear]),
                    startPoint: CGPoint(x: tailX, y: baseY),
                    endPoint: CGPoint(x: headX, y: baseY - lift * 0.5)
                ),
                style: StrokeStyle(lineWidth: CGFloat(lineWidth), lineCap: .round)
            )
        }

        // Tre luftvirvlar som snurrar förbi mitt i orkanbyn.
        for e in 0..<3 {
            let delay = 0.08 + Double(e) * 0.14
            let u = (age - delay) / 0.78
            guard u > 0, u < 1 else { continue }
            let env = sin(u * .pi)
            let cx = width * (-0.1 + 1.2 * u)
            let cy = height * (0.28 + Double(e) * 0.22) - sin(u * .pi) * 34.0
            let maxR = 26.0 + Double(e) * 10.0
            var spiral = Path()
            let steps = 28
            for s in 0...steps {
                let f = Double(s) / Double(steps)
                let a = f * .pi * 3.4 + u * 9.0 + Double(e) * 2.1
                let r = maxR * (0.18 + 0.82 * f)
                let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r * 0.68)
                if s == 0 { spiral.move(to: pt) } else { spiral.addLine(to: pt) }
            }
            ctx.stroke(
                spiral,
                with: .color(.white.opacity(env * 0.52)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        }

        // Ljusgnistor och stänk som rycks med i vinden.
        for s in 0..<28 {
            let h1 = fract(sin(Double(s + 51) * 19.19) * 31337.7)
            let h2 = fract(sin(Double(s + 51) * 91.73) * 14217.3)
            let delay = h1 * 0.45
            let dur = 0.36 + h2 * 0.36
            let u = (age - delay) / dur
            guard u > 0, u < 1 else { continue }
            let x = -20.0 + (width + 40.0) * u
            let y = height * (0.08 + 0.84 * h2) + sin(u * 9.0 + h1 * 6.0) * 18.0
            let streak = 10.0 + h1 * 18.0
            let env = sin(u * .pi)
            var spark = Path()
            spark.move(to: CGPoint(x: x - streak, y: y + 2))
            spark.addLine(to: CGPoint(x: x, y: y - 2))
            ctx.stroke(
                spark,
                with: .color((s.isMultiple(of: 3) ? Color.cyan : .white).opacity(env * 0.72)),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
            )
        }
    }

    private func fract(_ x: Double) -> Double { x - floor(x) }
}

private extension View {
    @ViewBuilder
    func orkanAction(enabled: Bool, action: @escaping () -> Void) -> some View {
        if enabled {
            accessibilityAction(named: "Aktivera Orkan", action)
        } else {
            self
        }
    }
}
