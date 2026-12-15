import SwiftUI

/// Smalt och kompakt skrivfält i vila (34), bredare och tightare med tangentbord (8), synkat med iOS tangentbordsfjäder.
struct ComposerInsets: ViewModifier {
    let keyboard: Bool
    var lift: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var still

    static func progress(bottomInset: CGFloat) -> CGFloat {
        min(1, max(0, (bottomInset - 44) / 140))
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, keyboard ? 8 : 34)
            .padding(.bottom, keyboard ? 8 : 34)
            .animation(still ? nil : .spring(duration: 0.32, bounce: 0), value: keyboard)
    }
}

/// Om den som läser är nära slutet av chatten.
struct Reading: Equatable {
    let length: CGFloat
    let height: CGFloat
    let newest: Bool

    init(length: CGFloat, distance: CGFloat, height: CGFloat) {
        self.length = length
        self.height = height
        newest = distance < 80
    }
}

/// Det är bara det frostade skrivfältet som suddar texten bakom sig.
/// Masken tonar ut meddelandena från fältets överkant. Himlen bredvid lämnas skarp.
struct ChatEdges: ViewModifier {
    @Binding var newest: Bool
    let composerHeight: CGFloat
    let fieldHeight: CGFloat
    var keyboard: Bool = false
    var top: CGFloat = 118
    /// Hur långt före överkanten orden börjar tona bort. I en bots chatt ska de vara borta innan de når namnet.
    var soft: CGFloat = 42

    func body(content: Content) -> some View {
        content
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .onScrollGeometryChange(for: Reading.self, of: { geometry in
                let bottom = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
                let length = geometry.contentSize.height
                return Reading(length: length, distance: length - bottom, height: geometry.containerSize.height)
            }, action: { before, now in
                // Nya svar eller ett tangentbord som åker upp ändrar storleken innan rullningen hinner med.
                if before.length == now.length && abs(before.height - now.height) < 1 {
                    newest = now.newest
                }
            })
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .clear, location: (top - soft) / top), .init(color: .black, location: 1)],
                                   startPoint: .top, endPoint: .bottom).frame(height: top)
                    Color.black
                    if fieldHeight > 0 {
                        let fade = min(44, fieldHeight)
                        LinearGradient(stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.82), location: 0.18),
                            .init(color: .black.opacity(0.26), location: 0.63),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom).frame(height: fade)
                        Color.clear.frame(height: fieldHeight - fade)
                    }
                }
                .ignoresSafeArea(.container, edges: .vertical)
            }
    }
}

struct PromptText: View {
    let text: String
    var spoken = false
    var flight: CGFloat = 0

    var body: some View {
        Text(text)
            .foregroundStyle(Color(white: spoken ? flight : 0))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(.white.opacity(0.9 * (1 - flight)), in: .rect(cornerRadius: 22))
    }
}

struct AnswerBlocks: View {
    let parts: RichText.Parts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(parts.blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let part):
                    AnswerText(text: part)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                case .code(let language, let body):
                    CodeCard(language: language, code: body)
                }
            }
        }
    }
}

struct WorkLine: View {
    let flock: Flock
    let width: CGFloat
    let text: String?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if still {
                WorkText(text: text ?? "Tänker").foregroundStyle(.white)
            } else {
                Color.clear.overlay(alignment: .topLeading) { FlockView(flock: flock, width: width) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Flock.rowHeight)
        .onAppear { flock.start(); flock.say(text, width: width) }
        .onChange(of: text) { flock.say(text, width: width) }
        .onChange(of: width) { flock.say(text, width: width) }
        .accessibilityElement()
        .accessibilityLabel(text ?? "Butlern tänker")
    }
}

/// Samma skrivfält i Chatt och Kod, inklusive måtten, glaset och knappbytet.
struct Composer<Actions: View>: View {
    @Binding var draft: String
    var focus: FocusState<Bool>.Binding
    let prompt: String
    let identifier: String
    let addLabel: String
    let sendLabel: String
    let ready: Bool
    let busy: Bool
    let project: String?
    var destination: ChatDraft? = nil
    let measure: (CGRect) -> Void
    let send: () -> Void
    @ViewBuilder let actions: () -> Actions
    @State private var microphone: CGRect = .zero

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(prompt, text: $draft, prompt: Text(prompt).fontWeight(.medium).foregroundStyle(Color.hint), axis: .vertical)
                .focused(focus)
                .accessibilityIdentifier(identifier)
                .font(.subheadline)
                .foregroundStyle(Color.ink)
                .tint(Color.ink)
                .lineLimit(1...6)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { measure($0) }
                .padding(.vertical, 13)
            Menu {
                actions()
            } label: {
                PlusSign().stroke(Color.sign, lineWidth: 2).frame(width: 13.7, height: 13.7)
                    .padding(.trailing, 6)
                    .frame(width: 40, height: 46, alignment: .trailing)
                    .contentShape(.rect)
            }
            .accessibilityLabel(addLabel)
            if ready { sendButton } else { talkButton }
        }
        .animation(.snappy(duration: 0.2), value: ready)
        .padding(.leading, 15)
        .frost(RoundedRectangle(cornerRadius: 23, style: .circular), white: 0.76)
    }

    private var talkButton: some View {
        Button { Voice.shared.start(from: CGPoint(x: microphone.midX, y: microphone.midY), project: project, destination: destination) } label: {
            MicSign().stroke(Color.sign, lineWidth: 2).frame(width: 16, height: 16)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { microphone = $0 }
                .offset(x: -2.6)
                .frame(width: 40, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Prata")
        .transition(.opacity)
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.ink, in: .circle)
                .frame(width: 40, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel(sendLabel)
        .opacity(busy ? 0.5 : 1)
        .disabled(busy)
        .transition(.scale.combined(with: .opacity))
    }
}
