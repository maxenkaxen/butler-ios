import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CodeView: View {
    let chat: ChatModel
    @Bindable var workspace: CodeWorkspace
    let keyboard: Bool
    var keyboardLift: CGFloat = 0
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var writing: Bool
    @State private var confirm: Confirmation?
    @State private var rising = false
    @State private var livePreview: LiveProject?
    @State private var zip: ProjectArchive?
    @State private var zipName = ""
    @State private var exporting = false
    @State private var downloading = false
    @State private var sendingToPc = false
    @State private var pcNotice: String?
    @State private var composerHeight: CGFloat = 80
    @State private var fieldHeight: CGFloat = 80
    @State private var newest = true
    @State private var flock = Flock()
    @State private var width: CGFloat = 0

    private struct Confirmation {
        let decision: Decision
        let project: CodeProject
    }

    private enum Decision: String {
        case stop = "Stoppa uppgiften?"
        case delete = "Radera projektet?"
        case undo = "Ångra senaste filändringen?"
        var verb: String {
            switch self {
            case .stop: "Stoppa"
            case .delete: "Radera"
            case .undo: "Ångra"
            }
        }
        var action: String {
            switch self {
            case .stop: "stop"
            case .delete: "delete"
            case .undo: "undo"
            }
        }
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                if let project = workspace.selected {
                    thread(project)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        if let problem = workspace.problem {
                            Text(problem).font(.subheadline)
                        }
                        if !workspace.ready {
                            heading("Kod")
                            Text("Butlern behöver uppdateras innan du kan öppna projekt.")
                        } else if let projects = workspace.projects {
                            index(projects)
                        } else if workspace.loading {
                            ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 70)
                        }
                        if !workspace.ready || workspace.problem != nil {
                            Button("Försök igen") { Task { await workspace.load(from: chat.server) } }
                                .buttonStyle(CardButton())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.top, 20)
                    .padding(.bottom, 48)
                }
            }
            .background {
                if let p = workspace.selected, p.running, !p.helpers.isEmpty {
                    let lights = p.stage == .consulting ? p.helpers : (p.contributors ?? [])
                    CouncilStars(count: 1 + lights.count, handoff: p.stage == .writing && !lights.isEmpty)
                        .frame(maxWidth: 350, maxHeight: 230)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                }
            }
            .defaultScrollAnchor(workspace.selected == nil ? .top : .bottom)
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { writing = false })
            .modifier(ChatEdges(newest: $newest, composerHeight: workspace.selected == nil ? 0 : composerHeight,
                                fieldHeight: workspace.selected == nil ? 0 : fieldHeight,
                                keyboard: keyboard,
                                top: workspace.selected == nil ? 118 : 156))
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 50)
                    if let project = workspace.selected { projectMenu(project) }
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                if let project = workspace.selected {
                    composer(project)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                }
            }
            .id(workspace.selected?.id)
            .onChange(of: workspace.selected?.id) {
                writing = false
                newest = true
                rising = false
                confirm = nil
                if workspace.selected == nil { fieldHeight = 80; composerHeight = 80 }
            }
            .onChange(of: workspace.selected.map(CodeReading.init)) { before, now in
                guard let target = now?.target(after: before, newest: newest) else { return }
                switch target {
                case .end: toEnd(reader)
                case .answer(let index):
                    withAnimation(still ? nil : .smooth) { reader.scrollTo("answer-\(index)", anchor: .top) }
                }
            }
            .onChange(of: writing) {
                rising = writing
                if writing { toEnd(reader) }
            }
            .onChange(of: keyboard) {
                if keyboard && writing {
                    newest = true
                    withAnimation(still ? nil : .spring(duration: 0.32, bounce: 0)) {
                        reader.scrollTo("end", anchor: .bottom)
                    }
                } else if !keyboard && newest {
                    withAnimation(still ? nil : .spring(duration: 0.32, bounce: 0)) {
                        reader.scrollTo("end", anchor: .bottom)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { before, height in
                if abs(height - before) > 1, rising || newest {
                    newest = true
                    if rising {
                        reader.scrollTo("end", anchor: .bottom)
                    } else {
                        withAnimation(still ? nil : .spring(duration: 0.32, bounce: 0)) {
                            reader.scrollTo("end", anchor: .bottom)
                        }
                    }
                }
            }
            .task(id: rising) {
                guard rising else { return }
                do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
                rising = false
            }
            .refreshable { await workspace.load(from: chat.server) }
        }
        .foregroundStyle(.white)
        .animation(still ? nil : .smooth(duration: 0.25), value: workspace.selected?.id)
        .onChange(of: chat.menuOpen) { if chat.menuOpen { writing = false } }
        .onChange(of: workspace.panel?.id) { if workspace.panel != nil { writing = false } }
        .onChange(of: Voice.shared.inCall) { if Voice.shared.inCall { writing = false } }
        .fileExporter(isPresented: $exporting, document: zip, contentType: .zip, defaultFilename: zipName) { result in
            zip = nil
            if case .failure = result { workspace.problem = "Det gick inte att spara projektet." }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            await workspace.load(from: chat.server)
            // Om strömmen går ned hämtar vi läget medan något arbetar.
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                if workspace.selected?.running == true || workspace.projects?.contains(where: \.running) == true {
                    await workspace.load(from: chat.server)
                }
            }
        }
        .sheet(item: $workspace.panel) { panel in
            switch panel {
            case .team(let project):
                TeamSheet(workspace: workspace, project: project, server: chat.server)
            case .file(let project):
                ProjectFileSheet(workspace: workspace, project: project, server: chat.server)
            }
        }
        .fullScreenCover(item: $livePreview) { CodeLiveSheet(project: $0) }
        .alert("Skickat till datorn", isPresented: Binding(get: { pcNotice != nil }, set: { if !$0 { pcNotice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pcNotice ?? "")
        }
        .alert(confirm?.decision.rawValue ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
               presenting: confirm) { choice in
            Button("Avbryt", role: .cancel) {}
            Button(choice.decision.verb, role: .destructive) {
                update(choice.decision.action, choice.project)
            }
        } message: { choice in
            if choice.decision == .delete { Text("Alla filer och svar i \(choice.project.title) försvinner permanent.") }
            else if choice.decision == .undo { Text("Projektet får tillbaka filerna som de var före den senaste ändringen.") }
            else { Text("Sparade filer lämnas orörda.") }
        }
    }

    private func toEnd(_ reader: ScrollViewProxy) {
        newest = true
        withAnimation(still ? nil : .smooth) { reader.scrollTo("end", anchor: .bottom) }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 30, design: .serif))
            .shadow(color: .black.opacity(0.3), radius: 5)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func index(_ projects: [CodeProject]) -> some View {
        if projects.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color.ink)
                    .frame(width: 64, height: 64).frost(Circle(), white: 0.46)
                    .accessibilityHidden(true)
                heading("Ditt första projekt")
                Text("Välj vem som leder arbetet och vilka som får hjälpa till.")
                    .multilineTextAlignment(.center)
                    .font(.subheadline)
                    .frame(maxWidth: 265)
                Button("Skapa projekt") { workspace.newProject() }.buttonStyle(CardButton(dark: true))
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 88)
        } else {
            HStack {
                heading("Projekt")
                Spacer()
                if workspace.loading { ProgressView().tint(.white).controlSize(.small) }
            }
            if projects.count > 4 || !workspace.search.isEmpty {
                TextField("Sök projekt", text: $workspace.search, prompt: Text("Sök projekt").foregroundStyle(Color.hint))
                    .foregroundStyle(Color.ink)
                    .tint(Color.ink)
                    .padding(14).paper(18)
            }
            let matches = projects.filter { workspace.search.isEmpty || $0.title.localizedCaseInsensitiveContains(workspace.search) }
            if matches.isEmpty { Text("Inga projekt matchar sökningen.").font(.subheadline) }
            let first = workspace.search.isEmpty ? matches.max(by: { $0.updated < $1.updated }) : nil
            if let first {
                ProjectSpotlight(project: first, server: chat.server, play: { livePreview = $0 }) {
                    Haptics.tap()
                    Task { await workspace.open(first, at: chat.server) }
                }
                .id(first.id)
                .disabled(workspace.saving || workspace.loading)
                if matches.count > 1 {
                    Divider().overlay(.white.opacity(0.18))
                }
            }
            LazyVStack(spacing: 4) {
                ForEach(matches.filter { $0.id != first?.id }) { project in
                    Button { Task { await workspace.open(project, at: chat.server) } } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "folder").font(.body)
                            Text(project.title)
                                .font(.system(size: 21, design: .serif))
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if project.running { ProgressView().tint(.white).controlSize(.small) }
                            else if project.stage == .failed {
                                Circle().fill(Color(red: 1, green: 0.83, blue: 0.57)).frame(width: 7, height: 7)
                            }
                            Image(systemName: "chevron.right").font(.caption.bold()).opacity(0.7)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 56)
                        .contentShape(.rect)
                    }
                    .buttonStyle(Press())
                    .disabled(workspace.saving || workspace.loading)
                    .accessibilityLabel(project.title)
                    .accessibilityValue(project.status)
                }
            }
        }
    }

    private func projectMenu(_ p: CodeProject) -> some View {
        Menu {
            if CodeLiveRunner.canRun(p.files) {
                Button("Testa live", systemImage: "play.fill") {
                    Haptics.tap()
                    livePreview = LiveProject(p)
                }
                Divider()
            }
            Button("Ändra team och namn", systemImage: "person.2") { workspace.panel = .team(p) }
                .disabled(p.running)
            if chat.server != nil, p.count > 0 {
                Button("Skicka till min dator", systemImage: "desktopcomputer") { sendToPc(p) }
                    .disabled(sendingToPc || p.running)
                Button("Exportera projekt", systemImage: "square.and.arrow.up") { export(p) }
                    .disabled(downloading)
            }
            if p.canUndo == true {
                Button("Ångra filändring", systemImage: "arrow.uturn.backward") { confirm = Confirmation(decision: .undo, project: p) }.disabled(p.running)
            }
            Divider()
            Button("Radera projekt", systemImage: "trash", role: .destructive) { confirm = Confirmation(decision: .delete, project: p) }
                .disabled(p.running)
        } label: {
            HStack(spacing: 6) {
                Text(p.title).font(.system(size: 21, design: .serif)).lineLimit(1)
                if downloading || sendingToPc { ProgressView().controlSize(.mini).tint(.white) }
                else { Image(systemName: "chevron.down").font(.caption2.weight(.bold)).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .disabled(workspace.saving)
        .accessibilityLabel("Projektmeny")
        .accessibilityValue(p.title)
    }

    private func thread(_ project: CodeProject) -> some View {
        let turns = project.history ?? []
        let canRunLive = CodeLiveRunner.canRun(project.files)
        return LazyVStack(alignment: .leading, spacing: 18) {
            ForEach(Array(turns.enumerated()), id: \.offset) { index, turn in
                let showLive = canRunLive && index == turns.count - 1 && !turn.answer.isEmpty
                CodeExchange(index: index, turn: turn, previous: project.previousPreview(for: index), server: chat.server, onLive: showLive ? {
                    Haptics.tap()
                    livePreview = LiveProject(project)
                } : nil) {
                    workspace.setDraft(turn.prompt, for: project.id)
                    writing = true
                }
            }
            if project.running {
                HStack(spacing: 8) {
                    WorkLine(flock: flock, width: width, text: "Tänker")
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    Button { confirm = Confirmation(decision: .stop, project: project) } label: {
                        Image(systemName: "stop.circle").font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Stoppa uppgiften")
                }
            } else {
                if let issue = project.issue { Text(issue).font(.subheadline) }
                else if project.stage == .stopped { WorkText(text: "Stoppat") }
            }
            Color.clear.frame(height: 1).id("end")
        }
        .buttonStyle(Press())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 14)
    }

    private func update(_ action: String, _ project: CodeProject) {
        Task { await workspace.save(action, project: project, at: chat.server) }
    }

    private func export(_ project: CodeProject) {
        guard let server = chat.server, !downloading else { return }
        downloading = true
        Task {
            defer { downloading = false }
            do {
                let data = try await server.archive(project)
                guard workspace.selected?.id == project.id, chat.screen == .code else { return }
                zip = ProjectArchive(data)
                let clean = project.title.filter { $0.isLetter || $0.isNumber || "-_ ".contains($0) }
                zipName = clean.isEmpty ? "Projekt" : clean
                exporting = true
            } catch { workspace.problem = CodeWorkspace.words(error) }
        }
    }

    private func sendToPc(_ project: CodeProject) {
        guard let server = chat.server, !sendingToPc else { return }
        sendingToPc = true
        workspace.problem = nil
        Task {
            defer { sendingToPc = false }
            do {
                let transfer = try await server.sendCodeToPc(project)
                Haptics.success()
                let word = transfer.files == 1 ? "fil" : "filer"
                pcNotice = "\(transfer.files) \(word) sparades i \(transfer.path)"
            } catch {
                Haptics.warning()
                workspace.problem = CodeWorkspace.words(error)
            }
        }
    }

    private func composer(_ project: CodeProject) -> some View {
        VStack(spacing: 8) {
            if let issue = workspace.problem ?? Voice.shared.problem { Text(issue).font(.footnote).foregroundStyle(.white) }
            if workspace.draft.utf16.count > 8000 { Text("Uppgiften får vara högst 8 000 tecken.").font(.footnote) }
            let draft = Binding(get: { workspace.selected?.id == project.id ? workspace.draft : "" },
                                set: { workspace.setDraft($0, for: project.id) })
            Composer(draft: draft, focus: $writing, prompt: project.history?.isEmpty == false ? "Skriv ett meddelande" : "Beskriv din uppgift", identifier: "koduppgift",
                     addLabel: "Projektverktyg", sendLabel: "Starta uppgift",
                     ready: !workspace.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                     busy: workspace.saving || project.running || workspace.draft.utf16.count > 8000,
                     project: project.id, measure: { _ in }, send: {
                         writing = false
                         Task { await workspace.run(in: project.id, at: chat.server) }
                     }) {
                Button("Lägg till filer", systemImage: "doc.badge.plus") { workspace.panel = .file(project) }
                    .disabled(project.running)
            }
            .modifier(ComposerInsets(keyboard: keyboard, lift: keyboardLift))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldHeight = $0 }
        }
        .disabled(workspace.saving)
    }
}

private struct ProjectArchive: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// I samtalet syns bara frågan och svaret. Håll inne för fler val.
private struct CodeExchange: View {
    let index: Int
    let turn: CodeTurn
    let previous: CodePreview?
    let server: Server?
    let onLive: (() -> Void)?
    let reuse: () -> Void
    @State private var comparing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PromptText(text: turn.prompt)
                .contextMenu {
                    Button("Återanvänd uppgift", systemImage: "arrow.uturn.backward", action: reuse)
                    Button("Kopiera", systemImage: "doc.on.doc") { UIPasteboard.general.string = turn.prompt }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
            if !turn.answer.isEmpty {
                let parts = RichText.parts(turn.answer)
                VStack(alignment: .leading, spacing: 10) {
                    AnswerBlocks(parts: parts)
                        .contextMenu {
                            Button("Kopiera", systemImage: "doc.on.doc") { UIPasteboard.general.string = turn.answer }
                        }
                    if !parts.links.isEmpty { LinkChips(items: parts.links) }
                    if let preview = turn.preview {
                        PhotoPile(photos: [Photo(file: preview.file)], server: server, portrait: preview.mobile == true)
                            .id(preview.file)
                        if let previous {
                        Button { comparing = true } label: {
                            Label("Jämför", systemImage: "rectangle.split.2x1").font(.footnote.weight(.medium))
                        }
                        .accessibilityLabel("Jämför med föregående bild")
                        .fullScreenCover(isPresented: $comparing) {
                            DesignComparison(before: previous, after: preview, server: server)
                        }
                    }
                    if preview.sketch {
                            Text("Skiss").font(.footnote.weight(.medium))
                        }
                    } else if turn.noPreview == true {
                        Text("Bilden gick inte att skapa.").font(.footnote)
                    }
                    if let onLive {
                        Button(action: onLive) {
                            Label("Testa live", systemImage: "play.fill")
                        }
                        .buttonStyle(CardButton(dark: true))
                        .padding(.top, 2)
                    }
                    if turn.outcome == "undone" {
                        Text("Ångrat").font(.footnote).opacity(0.8)
                    }
                }
                .id("answer-\(index)")
            }
        }
    }
}
