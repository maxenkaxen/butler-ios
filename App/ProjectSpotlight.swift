import SwiftUI
import UIKit

/// Senaste projektet ligger öppet mot galaxen. Resten av listan behöver
/// varken hämta bilder eller läsa in någon projektkod.
struct ProjectSpotlight: View {
    let project: CodeProject
    let server: Server?
    let play: (LiveProject) -> Void
    let open: () -> Void
    @State private var fetched: CodeProject?

    private var detail: CodeProject {
        guard let fetched, fetched.id == project.id, fetched.revision == project.revision else { return project }
        return fetched
    }

    private var excerpt: String {
        if let turn = detail.recentTurn {
            let text = turn.answer.isEmpty ? turn.prompt : turn.answer
            return RichText.plain(text).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    var body: some View {
        let note = excerpt
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 7) {
                            if project.running { ProgressView().tint(.white).controlSize(.small) }
                            Text(project.stage == .ready ? "Senast ändrat" : project.status)
                                .font(.subheadline.weight(.medium)).opacity(0.82)
                        }
                        Text(project.title)
                            .font(.system(size: 29, design: .serif))
                            .lineLimit(3).minimumScaleFactor(0.8)
                        if !note.isEmpty {
                            Text(note).font(.subheadline).lineLimit(3).opacity(0.9)
                        }
                        Label("Fortsätt", systemImage: "arrow.right")
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 5)
                    }
                    .shadow(color: .black.opacity(0.48), radius: 4, y: 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ProjectArt(preview: detail.recentTurn?.preview, server: server)
                        .frame(width: 116, height: 156)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .contentShape(.rect)
            }
            .buttonStyle(Press())
            .accessibilityLabel(project.title)
            .accessibilityValue(detail.status)
            if let live = LiveProject(detail) {
                Button {
                    Haptics.tap()
                    play(live)
                } label: {
                    Label("Testa live", systemImage: "play.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.ink)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .frost(Capsule(), white: 0.6)
                }
                .buttonStyle(Press())
            }
        }
        .padding(.vertical, 8)
        .task(id: project.revision) {
            guard project.files == nil, !project.running, let server else { return }
            if let value = try? await server.project(project.id), !Task.isCancelled,
               value.id == project.id, value.revision == project.revision {
                fetched = value
            }
        }
    }
}

private struct ProjectArt: View {
    let preview: CodePreview?
    let server: Server?
    @State private var image: UIImage?
    @State private var shown: String?

    var body: some View {
        ZStack {
            if let image, let preview, shown == preview.file {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: preview.mobile == true ? 13 : 7))
                    .shadow(color: .black.opacity(0.38), radius: 14, y: 6)
                    .rotationEffect(.degrees(5))
            } else {
                // En liten planet i samma färger som galaxen när det saknas en bild.
                let ice = Color(red: 0.6, green: 0.85, blue: 1)
                let dusk = Color(red: 0.54, green: 0.44, blue: 0.94)
                Circle()
                    .fill(RadialGradient(colors: [.white, ice, dusk, .black.opacity(0.35)],
                                         center: .topLeading, startRadius: 4, endRadius: 78))
                    .frame(width: 74, height: 74)
                    .shadow(color: dusk.opacity(0.85), radius: 20)
                Ellipse().stroke(.white.opacity(0.55), lineWidth: 0.8)
                    .frame(width: 122, height: 31)
                    .overlay(alignment: .trailing) {
                        Circle().fill(.white).frame(width: 7, height: 7).shadow(color: ice, radius: 5)
                    }
                    .rotationEffect(.degrees(-27))
            }
        }
        .task(id: preview?.file) {
            guard let preview else { image = nil; shown = nil; return }
            let value = try? await Pictures.shared.load(Photo(file: preview.file), from: server, full: false)
            guard !Task.isCancelled else { return }
            image = value
            shown = preview.file
        }
    }
}
