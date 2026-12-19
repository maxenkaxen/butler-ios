import SwiftUI

extension View {
    /// Korten under ett svar och listorna i menyn. Vitare än knapparna, för här ligger text.
    func paper(_ radius: CGFloat = 24) -> some View {
        foregroundStyle(Color.ink).frost(RoundedRectangle(cornerRadius: radius), white: 0.62)
    }

    /// Ett ark som dras upp när något ska ändras.
    func sheetPaper() -> some View {
        foregroundStyle(Color.ink)
            .tint(Color.ink)
            .environment(\.colorScheme, .light)
            .presentationBackground(Color(red: 0.93, green: 0.95, blue: 0.97))
            .presentationDragIndicator(.visible)
    }
}

/// Knapparna på ett kort: en mörk för det viktiga och ljusa för resten.
struct CardButton: ButtonStyle {
    var dark = false
    var wide = false

    func makeBody(configuration: Configuration) -> some View { Face(dark: dark, wide: wide, configuration: configuration) }

    private struct Face: View {
        let dark: Bool
        let wide: Bool
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(dark ? .white : Color.ink)
                .padding(.horizontal, 18)
                .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .background(dark ? Color.ink : .white.opacity(0.86), in: .rect(cornerRadius: 15))
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.snappy(duration: 0.18), value: configuration.isPressed)
                .contentShape(.rect(cornerRadius: 15))
        }
    }
}

struct CardView: View {
    let card: Card
    let chat: ChatModel
    private struct MailDraft: Identifiable {
        let id = UUID()
        let mail: Mail
    }
    @State private var editing: MailDraft?
    @State private var inspecting = false

    private var mail: Mail? { chat.mail(on: card) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let mail {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Till \(mail.to)").font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                    Text(mail.subject).font(.system(size: 21, design: .serif))
                }
                Text(mail.body)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.white.opacity(0.72), in: .rect(cornerRadius: 14))
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.title).font(.system(size: 21, design: .serif))
                    if !card.text.isEmpty { Text(card.text).font(.subheadline).foregroundStyle(Color.ink.opacity(0.8)) }
                }
            }
            if let instruction = card.instruction, !instruction.isEmpty {
                Button { inspecting = true } label: {
                    HStack(spacing: 5) {
                        Text("Läs hela uppdraget")
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 34)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $inspecting) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(card.title).font(.system(.title2, design: .serif))
                            Spacer()
                            Button("Klar") { inspecting = false }.buttonStyle(CardButton())
                        }
                        ScrollView {
                            Text(verbatim: instruction)
                                .font(.system(.body, design: .serif)).lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(24)
                    .presentationDetents([.medium, .large])
                    .sheetPaper()
                }
            }
            if card.state == .waiting { choices } else { outcome }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paper()
        .animation(.smooth(duration: 0.3), value: card.state)
        .sensoryFeedback(.success, trigger: card.state) { _, now in now == .done }
        .onChange(of: card.state) { if card.state != .waiting { editing = nil } }
        .sheet(item: $editing) { draft in
            MailSheet(mail: draft.mail) { chat.edit(card, to: $0) }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let blocked = card.blocked { Text(blocked).font(.footnote).foregroundStyle(Color.ink.opacity(0.75)) }
            HStack(spacing: 8) {
                Button(mail == nil ? "Ja" : "Skicka") { chat.answer(card, yes: true) }
                    .buttonStyle(CardButton(dark: true))
                    .disabled(card.blocked != nil)
                    .accessibilityLabel(mail == nil ? "Ja" : "Skicka mejlet")
                if let mail { Button("Ändra") { editing = MailDraft(mail: mail) }.buttonStyle(CardButton()) }
                Button(mail == nil ? "Nej" : "Släng") { chat.answer(card, yes: false) }.buttonStyle(CardButton())
            }
        }
        .transition(.opacity)
    }

    private var outcome: some View {
        HStack(spacing: 8) {
            if card.state == .running { ProgressView().tint(Color.ink) } else { Image(systemName: sign) }
            Text(result)
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 30)
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    private var result: String {
        switch card.state {
        case .waiting, .running: mail == nil ? "Gör det nu" : "Skickar"
        case .done: card.instruction == nil ? (mail == nil ? "Klart" : "Skickat") : "Uppdraget är godkänt"
        case .no: mail == nil ? "Du sa nej" : "Slängt, inget skickades"
        case .old: "För gammalt. Be Butlern om ett nytt."
        case .failed: mail == nil ? "Det gick inte" : "Gick inte att skicka"
        }
    }

    private var sign: String {
        switch card.state {
        case .waiting, .running, .old: "clock"
        case .done: "checkmark"
        case .no: "xmark"
        case .failed: "exclamationmark.triangle"
        }
    }
}

/// Ändrar mejlet. Inget skickas härifrån, det görs på kortet.
struct MailSheet: View {
    @State var mail: Mail
    let done: (Mail) -> Void
    @Environment(\.dismiss) private var dismiss

    private var ready: Bool {
        !mail.to.trimmingCharacters(in: .whitespaces).isEmpty && !mail.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetBar(title: "Ändra mejlet", ready: ready) {
                    done(mail)
                    dismiss()
                }
                field("Till") {
                    TextField("Till", text: $mail.to)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                field("Ämne") { TextField("Ämne", text: $mail.subject) }
                field("Text") { TextField("Text", text: $mail.body, axis: .vertical).lineLimit(6...) }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetPaper()
    }

    private func field(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.footnote.weight(.medium)).foregroundStyle(Color.ink.opacity(0.75)).accessibilityHidden(true)
            content().padding(14).background(.white, in: .rect(cornerRadius: 14))
        }
    }
}

/// Högst upp på ett ark: avbryt, klar och vad det gäller.
struct SheetBar: View {
    let title: String
    var ready = true
    var busy = false
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Avbryt") { dismiss() }.buttonStyle(CardButton())
                Spacer()
                Button(action: done) {
                    Text("Klar")
                        .opacity(busy ? 0 : 1)
                        .overlay { if busy { ProgressView().tint(.white) } }
                }
                .buttonStyle(CardButton(dark: true))
                .disabled(!ready || busy)
            }
            Text(title).font(.system(size: 28, design: .serif)).accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 8)
    }
}
