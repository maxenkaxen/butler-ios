import SwiftUI
import UIKit

struct DesignComparison: View {
    let before, after: CodePreview
    let server: Server?
    @Environment(\.dismiss) private var dismiss
    @State private var split: CGFloat = 0.5
    @State private var images: (UIImage, UIImage)?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(after.sketch ? "Jämför skisser" : "Jämför bilder")
                    .font(.system(.title2, design: .serif))
                Spacer()
                Button("Klar") { dismiss() }.buttonStyle(CardButton())
            }
            .padding(.horizontal, 20)
            Spacer()
            if let images {
                GeometryReader { area in
                    let size = area.size
                    let x = split * size.width
                    ZStack(alignment: .leading) {
                        picture(images.1, size)
                        picture(images.0, size)
                            .mask(alignment: .leading) { Rectangle().frame(width: x) }
                        Rectangle().fill(.white).frame(width: 1.5).shadow(radius: 3).offset(x: x-0.75)
                        Image(systemName: "chevron.left.chevron.right")
                            .font(.caption.bold()).foregroundStyle(.black)
                            .frame(width: 38, height: 38).background(.white, in: Circle()).shadow(radius: 5)
                            .position(x: min(size.width-19, max(19, x)), y: size.height/2)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged {
                        split = Self.fraction($0.location.x, width: size.width)
                    })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Bildjämförelse")
                    .accessibilityValue("\(Int(split * 100)) procent före")
                    .accessibilityAdjustableAction { direction in
                        split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
                    }
                }
                HStack {
                    Button("Före") { split = 1 }
                    Spacer()
                    Button("Båda") { split = 0.5 }
                    Spacer()
                    Button("Efter") { split = 0 }
                }.padding(.horizontal, 28)
            } else if failed {
                Text("Det gick inte att hämta båda bilderna.")
                Button("Försök igen") { attempt += 1 }.buttonStyle(CardButton())
            } else { ProgressView().tint(.white) }
            Spacer()
        }
        .padding(.vertical, 16)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .task(id: attempt) {
            failed = false
            do {
                let first = try await Pictures.shared.load(Photo(file: before.file), from: server, full: true)
                try Task.checkCancellation()
                let last = try await Pictures.shared.load(Photo(file: after.file), from: server, full: true)
                try Task.checkCancellation()
                images = (first, last)
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private func picture(_ image: UIImage, _ size: CGSize) -> some View {
        Image(uiImage: image).resizable().scaledToFit()
            .frame(width: size.width, height: size.height).background(.black)
    }

    static func fraction(_ x: CGFloat, width: CGFloat) -> CGFloat {
        min(1, max(0, x / max(1, width)))
    }
}
