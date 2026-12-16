import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

/// Draget innehåller en hänvisning inom den öppna chatten. Läs bara svaret
/// om det fortfarande finns kvar i samma chatt när fingret släpper.
struct AnswerTicket: Codable, Transferable {
    let row: String
    let visit: Int
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json).visibility(.ownProcess)
    }
}

struct Passage: Identifiable {
    let id = UUID()
    let text: String
    let destination: ChatModel.Screen

    static func append(_ passage: String, to draft: String) -> String {
        let quoted = passage.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = draft.isEmpty ? "" : "\n\n"
        return draft + separator + "Från ett tidigare svar\n«" + quoted + "»\n\n"
    }
}

extension ChatModel {
    @discardableResult
    func takeAlong(_ ticket: AnswerTicket, to screen: Screen) -> Bool {
        guard ticket.visit == visit, conversation, !menuOpen, passage == nil,
              let row = rows.first(where: { $0.id == ticket.row }), !row.mine, !row.isOpener,
              !row.message.text.isEmpty else { return false }
        passage = Passage(text: RichText.parts(row.message.text).chatText, destination: screen)
        Haptics.landed()
        return true
    }
}

struct TakeAlongButton: View {
    let chat: ChatModel
    let row: ChatRow
    var body: some View {
        let ticket = AnswerTicket(row: row.id, visit: chat.visit)
        Button("Ta vidare", systemImage: "arrow.up.forward") {
            chat.takeAlong(ticket, to: .bots)
        }
        .accessibilityLabel("Ta vidare")
        .accessibilityHint(chat.botThread ? "Välj en chatt, en bot eller ett projekt." : "Välj vart svaret ska eller dra pilen till en flik.")
        .draggable(ticket) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.forward")
                Text(RichText.plain(row.message.text)).lineLimit(2)
            }
            .font(.system(.subheadline, design: .serif))
            .foregroundStyle(Color.ink)
            .padding(14).frame(width: 226)
            .frost(RoundedRectangle(cornerRadius: 22), white: 0.86)
        }
    }
}

struct PassageSheet: View {
    let chat: ChatModel
    let createProject: (String) -> Void
    @State private var section: ChatModel.Screen
    @State private var text: String
    @State private var opening = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss

    init(chat: ChatModel, passage: Passage, createProject: @escaping (String) -> Void) {
        self.chat = chat
        self.createProject = createProject
        _section = State(initialValue: passage.destination)
        _text = State(initialValue: passage.text)
    }

    private var valid: Bool {
        !opening && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            Passage.append(text, to: "").utf16.count <= 8000
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("Ta vidare").font(.system(size: 28, design: .serif))
                    Spacer()
                    Button("Avbryt") { dismiss() }.buttonStyle(CardButton()).disabled(opening)
                }
                TextField("Välj text ur svaret", text: $text, axis: .vertical)
                    .lineLimit(1...4).font(.system(.body, design: .serif))
                    .accessibilityLabel("Text att ta med")
                    .disabled(opening)
                Text(valid || opening ? "Lägg i skrivfältet. Du väljer när du skickar." : "Välj en kortare text att ta med.")
                    .font(.footnote).foregroundStyle(.secondary)
                Picker("Välj plats", selection: $section) {
                    ForEach(ChatModel.Screen.allCases, id: \.self) { tab in Text(tab.title).tag(tab) }
                }
                .pickerStyle(.segmented)
                .disabled(opening)
                if let issue { Text(issue).font(.footnote) }
                Group {
                    switch section {
                    case .chat:
                        destination("Ny chatt", icon: "square.and.pencil") { bring(to: nil) }
                        ForEach(chat.threads.filter { $0.id != chat.open }) { thread in
                            destination(thread.title, icon: "bubble.left") { bring(to: thread.id) }
                        }
                    case .bots:
                        let bots = chat.companions.filter { $0.id != chat.open }
                        if bots.isEmpty { Text("Inga andra bottar på stranden än.").font(.subheadline) }
                        ForEach(bots) { bot in
                            Button { bring(to: bot.id) } label: {
                                HStack(spacing: 14) {
                                    BotFigureView(shape: bot.botShape, size: 44)
                                    Text(bot.name).font(.system(size: 21, design: .serif))
                                    Spacer()
                                }.contentShape(.rect)
                            }
                        }
                    case .code:
                        if chat.code.ready {
                            destination("Nytt projekt", icon: "folder.badge.plus") {
                                createProject(Passage.append(text, to: ""))
                                finishCode()
                            }
                            ForEach(chat.code.projects ?? []) { project in
                                destination(project.title, icon: "chevron.left.forwardslash.chevron.right") {
                                    bring(to: project)
                                }
                            }
                        }
                        if chat.code.loading || opening { ProgressView() }
                        if let problem = chat.code.problem { Text(problem).font(.footnote) }
                    }
                }
                .disabled(!valid)
                .buttonStyle(Press())
            }.padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.medium, .large])
        .presentationBackground(.thinMaterial)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(opening)
        .onChange(of: section) { issue = nil }
        .task(id: section) {
            if section == .code { await chat.code.load(from: chat.server) }
        }
    }

    private func destination(_ name: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).frame(width: 36)
                Text(name).font(.system(size: 20, design: .serif)).lineLimit(2)
                Spacer()
            }.frame(minHeight: 44).contentShape(.rect)
        }
    }

    private func bring(to id: String?) {
        guard chat.insertPassage(text, into: id) else {
            issue = "Det finns redan ett långt utkast här. Korta texten först."
            return
        }
        Haptics.landed()
        dismiss()
    }

    private func bring(to project: CodeProject) {
        opening = true
        Task {
            defer { opening = false }
            await chat.code.open(project, at: chat.server)
            guard chat.code.selected?.id == project.id, chat.passage != nil else { return }
            let next = Passage.append(text, to: chat.code.draft)
            guard next.utf16.count <= 8000 else { issue = "Korta texten så att den ryms med ditt utkast."; return }
            chat.code.setDraft(next, for: project.id)
            finishCode()
        }
    }

    private func finishCode() {
        if chat.botThread { chat.backToBots() }
        chat.select(.code)
        Haptics.landed()
        dismiss()
    }
}
