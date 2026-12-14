import SwiftUI

/// Skulpturala vita karaktärssiluetter med utskurna uttrycksfulla ögon.
/// Moln-siluetten följer exakt konturen från Maxs referensbild.
struct BotSilhouette: Shape {
    let shape: BotShape

    /// Exakt 72-punkters normaliserad kontur uppmätt direkt från Maxs molnfigur.
    private static let cloudPoints: [(CGFloat, CGFloat)] = [
        (0.9844, 0.5000), (0.9981, 0.5423), (1.0000, 0.5857), (1.0000, 0.6300), (0.9886, 0.6725), (0.9733, 0.7140),
        (0.9484, 0.7511), (0.9205, 0.7856), (0.8847, 0.8131), (0.8441, 0.8337), (0.8043, 0.8517), (0.7677, 0.8707),
        (0.7400, 0.9031), (0.7094, 0.9356), (0.6733, 0.9617), (0.6329, 0.9809), (0.5903, 0.9966), (0.5453, 1.0000),
        (0.5000, 1.0000), (0.4553, 0.9960), (0.4128, 0.9797), (0.3729, 0.9601), (0.3381, 0.9314), (0.3028, 0.9102),
        (0.2589, 0.9050), (0.2170, 0.8919), (0.1772, 0.8731), (0.1402, 0.8490), (0.1068, 0.8200), (0.0795, 0.7856),
        (0.0574, 0.7478), (0.0428, 0.7068), (0.0364, 0.6636), (0.0364, 0.6205), (0.0426, 0.5782), (0.0307, 0.5398),
        (0.0111, 0.5000), (0.0000, 0.4575), (0.0000, 0.4143), (0.0020, 0.3706), (0.0134, 0.3283), (0.0307, 0.2878),
        (0.0554, 0.2511), (0.0850, 0.2182), (0.1204, 0.1911), (0.1590, 0.1693), (0.2029, 0.1566), (0.2285, 0.1240),
        (0.2567, 0.0913), (0.2887, 0.0605), (0.3252, 0.0342), (0.3660, 0.0150), (0.4097, 0.0034), (0.4547, 0.0000),
        (0.5000, 0.0000), (0.5444, 0.0083), (0.5857, 0.0288), (0.6237, 0.0524), (0.6566, 0.0828), (0.7000, 0.0840),
        (0.7433, 0.0913), (0.7868, 0.1028), (0.8271, 0.1219), (0.8646, 0.1464), (0.8966, 0.1772), (0.9223, 0.2132),
        (0.9426, 0.2522), (0.9552, 0.2942), (0.9615, 0.3371), (0.9594, 0.3806), (0.9508, 0.4229), (0.9649, 0.4606),
    ]

    func path(in rect: CGRect) -> Path {
        switch shape {
        case .cloud:
            return smoothClosed(Self.cloudPoints, in: rect)
        case .circle:
            return Path(ellipseIn: rect.insetBy(dx: rect.width * 0.05, dy: rect.height * 0.05))
        case .squircle:
            return Path(roundedRect: rect.insetBy(dx: rect.width * 0.06, dy: rect.height * 0.08),
                        cornerRadius: min(rect.width, rect.height) * 0.34, style: .continuous)
        case .pebble:
            return organicPolar(in: rect) { a in
                0.43 + 0.035 * cos(a * 2 - 0.5) + 0.022 * sin(a * 3 + 0.4) - 0.014 * cos(a + 0.8)
            }
        case .pentagon:
            return organicPolar(in: rect) { a in
                0.405 + 0.068 * cos(a * 5 - .pi / 2) + 0.010 * sin(a * 2)
            }
        }
    }

    private func smoothClosed(_ normalized: [(CGFloat, CGFloat)], in rect: CGRect) -> Path {
        let pts = normalized.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) }
        guard pts.count >= 3 else { return Path() }
        var path = Path()
        let firstMid = CGPoint(x: (pts.last!.x + pts[0].x) / 2, y: (pts.last!.y + pts[0].y) / 2)
        path.move(to: firstMid)
        for i in pts.indices {
            let next = pts[(i + 1) % pts.count]
            let mid = CGPoint(x: (pts[i].x + next.x) / 2, y: (pts[i].y + next.y) / 2)
            path.addQuadCurve(to: mid, control: pts[i])
        }
        path.closeSubpath()
        return path
    }

    private func organicPolar(in rect: CGRect, radius: (Double) -> Double) -> Path {
        let count = 72
        let cx = rect.midX
        let cy = rect.midY
        let scale = min(rect.width, rect.height)
        var pts: [CGPoint] = []
        pts.reserveCapacity(count)
        for i in 0..<count {
            let a = Double(i) * (2 * .pi / Double(count))
            let r = radius(a) * Double(scale)
            pts.append(CGPoint(x: cx + CGFloat(cos(a) * r), y: cy + CGFloat(sin(a) * r)))
        }
        var path = Path()
        let start = CGPoint(x: (pts.last!.x + pts[0].x) / 2, y: (pts.last!.y + pts[0].y) / 2)
        path.move(to: start)
        for i in pts.indices {
            let next = pts[(i + 1) % pts.count]
            let mid = CGPoint(x: (pts[i].x + next.x) / 2, y: (pts[i].y + next.y) / 2)
            path.addQuadCurve(to: mid, control: pts[i])
        }
        path.closeSubpath()
        return path
    }
}

/// Den levande, lilla skulpturala karaktären med mjuka rörelser, blinkning och uttrycksfulla ögon.
struct BotFigureView: View {
    let shape: BotShape
    var expression: BotExpression = .idle
    var size: CGFloat = 44
    var animated: Bool = false
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if animated && !still {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: phase != .active)) { timeline in
                figure(at: timeline.date.timeIntervalSinceReferenceDate + delay)
            }
        } else {
            figure(at: 0)
        }
    }

    private func figure(at t: Double) -> some View {
        let active = animated && !still
        let bob = active ? CGFloat(sin(t * 1.55) * (expression == .thinking ? 2.2 : 1.5)) : 0
        let sway = active ? sin(t * 0.95) * (expression == .thinking ? 3.2 : 1.7) : 0
        let breath = active ? 1 + CGFloat(sin(t * 1.55 + 0.6) * 0.018) : 1
        let tilt: Double = switch expression {
        case .curious: 4.5
        case .thinking: sway + 2.5
        case .sad: -3.0
        default: sway
        }
        // Naturlig blinkning ungefär var 4,2 sekund i viloläge
        let blinkCycle = active ? t.truncatingRemainder(dividingBy: 4.2) : 1.0
        let blinking = active && (expression == .idle || expression == .curious) && blinkCycle > 4.02
        let gazeX: CGFloat = active && expression == .thinking ? CGFloat(sin(t * 1.9) * 0.032) : 0
        let gazeY: CGFloat = expression == .thinking ? -0.038 : (expression == .sad ? 0.025 : 0)

        return ZStack {
            BotSilhouette(shape: shape)
                .fill(LinearGradient(
                    colors: [Color(red: 0.99, green: 0.99, blue: 1.0), Color(red: 0.92, green: 0.93, blue: 0.96)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .shadow(color: .black.opacity(0.28), radius: max(2, size * 0.09), y: max(1, size * 0.04))

            BotEyes(
                shape: shape,
                expression: blinking ? .sleep : expression,
                gaze: CGPoint(x: gazeX, y: gazeY)
            )
            .foregroundStyle(Color(red: 0.08, green: 0.09, blue: 0.12))
        }
        .frame(width: size, height: size)
        .scaleEffect(x: breath, y: 2 - breath)
        .rotationEffect(.degrees(tilt))
        .offset(y: bob)
        .accessibilityHidden(true)
    }
}

/// Ögonen är utskurna ur siluetten i exakt samma proportioner och charmiga snedställning som referensbilden.
private struct BotEyes: View {
    let shape: BotShape
    let expression: BotExpression
    let gaze: CGPoint

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let ink = Color(red: 0.08, green: 0.09, blue: 0.12)
            // Större, bredare och avlånga ögon med molnets charmiga lilla vinkling uppåt åt höger.
            let leftCenter = CGPoint(
                x: (shape == .cloud ? 0.305 : 0.322) * w + gaze.x * w,
                y: (shape == .cloud ? 0.440 : 0.450) * h + gaze.y * h
            )
            let rightCenter = CGPoint(
                x: (shape == .cloud ? 0.678 : 0.678) * w + gaze.x * w,
                y: (shape == .cloud ? 0.405 : 0.450) * h + gaze.y * h
            )
            let strokeWidth = max(2.2, w * 0.098)
            let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)

            func drawArch(center: CGPoint, upward: Bool, tiltY: CGFloat = 0) {
                let half = w * (upward ? 0.124 : 0.116)
                let lift = (upward ? -1 : 1) * h * (upward ? 0.088 : 0.072)
                var p = Path()
                p.move(to: CGPoint(x: center.x - half, y: center.y + (upward ? 0.026 * h : -0.016 * h) + tiltY))
                p.addQuadCurve(
                    to: CGPoint(x: center.x + half, y: center.y + (upward ? 0.012 * h : -0.022 * h) - tiltY),
                    control: CGPoint(x: center.x, y: center.y + lift)
                )
                ctx.stroke(p, with: .color(ink), style: style)
            }

            func drawOpen(center: CGPoint, rx: CGFloat, ry: CGFloat, angle: Double = 0) {
                var inner = ctx
                inner.translateBy(x: center.x, y: center.y)
                inner.rotate(by: .radians(angle))
                let rect = CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)
                inner.fill(Path(ellipseIn: rect), with: .color(ink))
            }

            let cloudTilt: Double = shape == .cloud ? -0.09 : 0

            switch expression {
            case .happy, .notify:
                // Breda, tjocka och glada båg-ögon i exakt samma skala som Maxs bild.
                drawArch(center: leftCenter, upward: true, tiltY: shape == .cloud ? 0.010 * h : 0)
                drawArch(center: rightCenter, upward: true, tiltY: shape == .cloud ? 0.010 * h : 0)
            case .sleep:
                drawArch(center: leftCenter, upward: false)
                drawArch(center: rightCenter, upward: false)
            case .wink:
                drawArch(center: leftCenter, upward: true, tiltY: shape == .cloud ? 0.010 * h : 0)
                drawOpen(center: rightCenter, rx: w * 0.086, ry: h * 0.132, angle: cloudTilt)
            case .surprised:
                drawOpen(center: leftCenter, rx: w * 0.098, ry: h * 0.145, angle: cloudTilt)
                drawOpen(center: rightCenter, rx: w * 0.098, ry: h * 0.145, angle: cloudTilt)
            case .curious:
                drawOpen(center: leftCenter, rx: w * 0.076, ry: h * 0.114, angle: cloudTilt)
                drawOpen(center: rightCenter, rx: w * 0.094, ry: h * 0.142, angle: cloudTilt)
            case .thinking:
                drawOpen(center: leftCenter, rx: w * 0.078, ry: h * 0.116, angle: cloudTilt)
                drawOpen(center: rightCenter, rx: w * 0.090, ry: h * 0.136, angle: cloudTilt)
            case .sad:
                drawOpen(center: leftCenter, rx: w * 0.088, ry: h * 0.092, angle: -0.22)
                drawOpen(center: rightCenter, rx: w * 0.088, ry: h * 0.092, angle: 0.22)
            case .idle:
                drawOpen(center: leftCenter, rx: w * 0.086, ry: h * 0.132, angle: cloudTilt)
                drawOpen(center: rightCenter, rx: w * 0.086, ry: h * 0.132, angle: cloudTilt)
            }
        }
    }
}
