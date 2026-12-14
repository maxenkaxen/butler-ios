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

/// De tre nivåerna, precis ovanför skrivfältet när tangentbordet är uppe.
struct LevelRow: View {
    let chosen: ChatLevel
    let choose: (ChatLevel) -> Void
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ChatLevel.allCases) { level in
                let selected = level == chosen
                Button { withAnimation(still ? nil : .snappy(duration: 0.28)) { choose(level) } } label: {
                    HStack(spacing: 7) {
                        WindSign(strength: (ChatLevel.allCases.firstIndex(of: level) ?? 0) + 1)
                            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .frame(width: 17, height: 15)
                        Text(level.name).font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(selected ? .white : Color.ink.opacity(0.86))
                    .padding(.leading, 12)
                    .padding(.trailing, 15)
                    .frame(height: 38)
                    .background { if selected { Capsule().fill(Color.ink).matchedGeometryEffect(id: "vald", in: glass) } }
                    .frame(height: 44)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(level.name)
                .accessibilityHint(level.note)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .frost(Capsule(), white: 0.45)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: chosen)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Nivå")
    }
}
