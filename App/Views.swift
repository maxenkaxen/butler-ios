import SwiftUI

struct Backdrop: View {
    var soft: Bool
    var body: some View {
        Color.black.overlay {
            Image(soft ? "RomMjuk" : "Rom").resizable().scaledToFill()
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Apples glas där det finns, annars vanlig oskärpa.
    @ViewBuilder func glass() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        } else {
            background(.ultraThinMaterial, in: .rect(cornerRadius: 26))
        }
    }
}

struct PairView: View {
    let chat: ChatModel
    @State private var busy = false

    var body: some View {
        VStack(spacing: 18) {
            Text("Skriv /app till Butlern i iMessage, kopiera länken och klistra in den här.")
                .font(.system(size: 20, design: .serif))
                .multilineTextAlignment(.center)
            PasteButton(payloadType: String.self) { links in
                guard let link = links.first else { return }
                Task { @MainActor in
                    busy = true
                    await chat.pair(link)
                    busy = false
                }
            }
            .buttonBorderShape(.capsule)
            .disabled(busy)
            if busy { ProgressView() }
            if let problem = chat.problem { Text(problem).font(.callout).multilineTextAlignment(.center) }
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop(soft: true) }
    }
}
