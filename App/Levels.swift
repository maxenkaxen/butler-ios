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

/// Handritad virvel med ett öppet öga. Samma penna som nivåernas vågor.
struct CycloneSign: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        return Path { path in
            for sign: CGFloat in [-1, 1] {
                func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: rect.midX + x * scale * sign, y: rect.midY + y * scale * sign)
                }
                path.move(to: p(-8.6, 8.6))
                path.addCurve(to: p(6.7, 0), control1: p(-0.2, 10.1), control2: p(6.9, 6.6))
                path.addCurve(to: p(-4.3, -2.0), control1: p(6.5, -6.2), control2: p(-1.6, -8.0))
            }
            path.addEllipse(in: CGRect(x: rect.midX - 1.15 * scale, y: rect.midY - 1.15 * scale,
                                       width: 2.3 * scale, height: 2.3 * scale))
        }
    }
}

/// Svepen för sidomenyn och flikarna ska bedöma var fingret började, inte var det är nu.
final class WindZone {
    var frame = CGRect.null

    func contains(_ point: CGPoint) -> Bool {
        !frame.isNull && !frame.isEmpty && frame.insetBy(dx: -2, dy: -2).contains(point)
    }
}

/// Hela draget ryms i den vanliga nivåväljaren. Bris och Vind är alltid vanliga knappar.
struct LevelRow: View {
    let chosen: ChatLevel
    let choose: (ChatLevel) -> Void
    var orkan = false
    var allowOrkan = false
    var detail = "Automatiskt"
    var zone: WindZone?
    var onOrkan: ((Bool) -> Void)?
    var onEditOrkan: (() -> Void)?
    var onPull: ((CGFloat) -> Void)?

    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var still
    @GestureState private var tracking = false
    @State private var pull: CGFloat = 0
    @State private var pullStage = 0

    static func orkanPullProgress(translation: CGSize) -> CGFloat {
        guard translation.width > 10, translation.width > abs(translation.height) * 1.35 else { return 0 }
        return min(1, (translation.width - 10) / 68)
    }

    static func orkanShouldTrigger(translation: CGSize, predicted: CGSize) -> Bool {
        let progress = orkanPullProgress(translation: translation)
        guard progress > 0 else { return false }
        if progress >= 0.82 { return true }
        return translation.width >= 38 && predicted.width >= 95 && predicted.width > abs(predicted.height) * 1.35
    }

    static func orkanStage(for progress: CGFloat) -> Int {
        switch progress {
        case 0.82...: 4
        case 0.72...: 3
        case 0.48...: 2
        case 0.22...: 1
        default: 0
        }
    }

    private var change: Animation? { still ? nil : .spring(duration: 0.34, bounce: 0.13) }

    var body: some View {
        Group {
            if allowOrkan && orkan {
                OrkanChoice(detail: detail, edit: { onEditOrkan?() }, remove: { onOrkan?(false) })
                    .transition(.opacity)
            } else {
                levels.transition(.opacity)
            }
        }
        .frame(maxWidth: 296)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(change, value: orkan)
        .sensoryFeedback(.selection, trigger: chosen)
        .onChange(of: tracking) { if !tracking && pull > 0 { finish() } }
        .onChange(of: allowOrkan) { if !allowOrkan { resetPull() } }
        .onDisappear { resetPull() }
    }

    private var levels: some View {
        HStack(spacing: 0) {
            levelButton(.bris)
            levelButton(.vind)
            if allowOrkan {
                levelButton(.storm)
                    .highPriorityGesture(orkanDrag)
                    .accessibilityAction(named: "Aktivera Orkan") { igniteOrkan() }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { zone?.frame = $0 }
                    .onDisappear { zone?.frame = .null }
            } else {
                levelButton(.storm)
            }
        }
        .padding(.horizontal, 3)
        .frost(Capsule(), white: 0.45)
        .overlay {
            if pull > 0 {
                OrkanPull(progress: pull, ready: Self.orkanStage(for: pull) == 4)
                    .opacity(min(1, Double(pull) * 3.8))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nivå")
    }

    private func levelButton(_ level: ChatLevel) -> some View {
        let selected = level == chosen
        let storm = allowOrkan && level == .storm
        return Button {
            if selected && storm { igniteOrkan() }
            else { withAnimation(change) { choose(level) } }
        } label: {
            HStack(spacing: 6) {
                WindSign(strength: (ChatLevel.allCases.firstIndex(of: level) ?? 0) + 1)
                    .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 17, height: 15)
                Text(level.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            .foregroundStyle(selected ? .white : Color.ink.opacity(0.86))
            .padding(.horizontal, 6)
            .padding(.trailing, storm ? 7 : 0)
            .frame(maxWidth: .infinity, minHeight: 38)
            .overlay(alignment: .trailing) {
                if storm {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(selected ? Color.white.opacity(0.92) : Color.ink.opacity(0.49))
                        .padding(.trailing, 7)
                        .accessibilityHidden(true)
                }
            }
            .background {
                if selected { Capsule().fill(Color.ink).matchedGeometryEffect(id: "vald", in: glass) }
            }
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(level.name)
        .accessibilityHint(storm ? (selected ? "Tryck igen för Orkan eller dra åt höger." : "Dra åt höger för Orkan.") : level.note)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var orkanDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($tracking) { _, flag, _ in flag = true }
            .onChanged { value in
                let progress = Self.orkanPullProgress(translation: value.translation)
                if progress != pull {
                    pull = progress
                    onPull?(progress)
                }
                let stage = Self.orkanStage(for: progress)
                if stage > pullStage {
                    if stage == 1 || stage == 4 { Haptics.orkanPull(stage: stage) }
                    pullStage = stage
                }
            }
            .onEnded { value in
                if Self.orkanShouldTrigger(translation: value.translation, predicted: value.predictedEndTranslation) {
                    igniteOrkan()
                } else { finish() }
            }
    }

    private func igniteOrkan() {
        guard allowOrkan, !orkan else { return }
        Haptics.orkanBurst()
        resetPull()
        withAnimation(change) { onOrkan?(true) }
    }

    private func finish() {
        withAnimation(change) { resetPull() }
    }

    private func resetPull() {
        pull = 0
        pullStage = 0
        onPull?(0)
    }
}

/// Under fingret samlas vindstrecken i en virvel. Kapseln behåller samma bredd.
private struct OrkanPull: View {
    let progress: CGFloat
    let ready: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let travel = min(1.0, progress / 0.82)
        HStack(spacing: 8) {
            Text("Orkan").font(.subheadline.weight(.semibold))
            Text(ready ? "Släpp" : "Dra vidare")
                .font(.caption.weight(.medium)).opacity(0.82).lineLimit(1)
            Spacer(minLength: 0)
            CycloneSign()
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 23, height: 23)
                .rotationEffect(.degrees(still ? 0 : Double(travel) * 225))
                .foregroundStyle(ready ? Color.ink : .white)
                .frame(width: 36, height: 36)
                .background(.white.opacity(ready ? 0.96 : 0.16), in: Circle())
                .offset(x: still ? 0 : -52 * (1 - travel))
        }
        .padding(.leading, 17)
        .padding(.trailing, 4)
        .frame(height: 44)
        .foregroundStyle(.white)
        .background(OrkanGlass())
        .overlay(alignment: .bottom) {
            Capsule().fill(.white.opacity(0.58)).frame(width: travel * 116, height: 1.5).padding(.bottom, 4)
        }
    }
}

private struct OrkanGlass: View {
    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [Color(red: 0.075, green: 0.114, blue: 0.18), Color.ink],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Capsule().strokeBorder(LinearGradient(
                    colors: [.white.opacity(0.26), .white.opacity(0.82), .white.opacity(0.21)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.14), radius: 5, y: 3)
    }
}

/// Samma knapp visas efter att tangentbordet stängts.
struct OrkanChoice: View {
    let detail: String
    let edit: () -> Void
    let remove: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 0) {
            Button(action: edit) {
                HStack(spacing: 8) {
                    TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still)) { timeline in
                        let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 11)
                        CycloneSign()
                            .stroke(style: StrokeStyle(lineWidth: 2.15, lineCap: .round))
                            .rotationEffect(.degrees(still ? 0 : -time * 360 / 11))
                    }
                    .frame(width: 23, height: 23)
                    Text("Orkan").font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption.weight(.medium)).opacity(0.76)
                        .lineLimit(1).minimumScaleFactor(0.72)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)).opacity(0.78)
                }
                .padding(.leading, 15)
                .padding(.trailing, 10)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .accessibilityLabel("Orkan")
            .accessibilityValue(detail)
            .accessibilityHint("Gäller nästa fråga. Tryck för att välja vilka som hjälper till.")
            Color.white.opacity(0.23).frame(width: 0.5, height: 19)
            Button {
                Haptics.landed()
                withAnimation(still ? nil : .snappy(duration: 0.29)) { remove() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Stäng av Orkan")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(maxWidth: 296)
        .background(OrkanGlass())
    }
}
