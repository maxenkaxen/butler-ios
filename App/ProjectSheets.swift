import SwiftUI
import UniformTypeIdentifiers

struct TeamSheet: View {
    let workspace: CodeWorkspace
    let project: CodeProject?
    let server: Server?
    @State private var team: CodeTeam
    @State private var leader: Brain
    @State private var helper: Brain
    @State private var newID = UUID().uuidString
    @Environment(\.dismiss) private var dismiss

    init(workspace: CodeWorkspace, project: CodeProject?, server: Server?) {
        self.workspace = workspace
        self.project = project
        self.server = server
        let team = project?.team ?? CodeTeam()
        let chosen = CodeTeam.company(team.lead) ?? .gpt
        _team = State(initialValue: team)
        _leader = State(initialValue: chosen)
        _helper = State(initialValue: team.helpers.first.flatMap(CodeTeam.company) ?? (chosen == .gemini ? .claude : .gemini))
    }

    private let companies = Brain.allCases.filter { $0 != .auto }.map { ($0, $0.name) }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(project == nil ? "Nytt projekt" : "Projekt och team")
                    .font(.system(size: 30, design: .serif))
                    .shadow(color: .black.opacity(0.25), radius: 6)
                    .accessibilityAddTraits(.isHeader)
                TextField("Projektnamn", text: $team.title, prompt: Text("Projektnamn").foregroundStyle(Color.hint))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.ink).tint(Color.ink)
                    .padding(.horizontal, 16).frame(width: 300, height: 46)
                    .frost(Capsule(), white: 0.76)
                    .accessibilityIdentifier("projektnamn")
                if team.clean.utf16.count > 64 { Text("Välj ett namn på högst 64 tecken.").font(.footnote) }
                VStack(spacing: 10) {
                    Text("Leder projektet").font(.system(size: 22, design: .serif))
                    Pills(choices: companies, choice: $leader)
                    ModelOptions(models: leader.models, picked: [team.lead], disabled: []) { model in
                        team.choose(model.id)
                    }
                    .id(leader)
                    .transition(.scale(scale: 0.94, anchor: .top).combined(with: .opacity))
                }
                .onChange(of: leader) {
                    if let usual = leader.usual { team.choose(usual.id) }
                }
                VStack(spacing: 10) {
                    Text("Hjälper till").font(.system(size: 22, design: .serif))
                    Text(team.helpers.isEmpty ? "Valfritt · högst två" : team.helpers.map(Brain.displayName).joined(separator: " · "))
                        .font(.footnote.weight(.medium)).multilineTextAlignment(.center)
                    Pills(choices: companies, choice: $helper)
                    ModelOptions(models: helper.models, picked: team.helpers, disabled: unavailable) { model in
                        team.toggle(model.id)
                    }
                    .id(helper)
                    .transition(.scale(scale: 0.94, anchor: .top).combined(with: .opacity))
                }
                Text("Valda modeller får uppgiften och projektets filer. Kod sparar automatiskt i din projektkopia.")
                    .multilineTextAlignment(.center).font(.footnote).frame(maxWidth: 295)
                if let problem = workspace.problem { Text(problem).font(.subheadline) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            HStack {
                Button("Avbryt") { dismiss() }.buttonStyle(CardButton())
                Spacer()
                Button("Klar", action: save).buttonStyle(CardButton(dark: true)).disabled(!team.valid || workspace.saving)
            }
            .padding(.horizontal, 20).padding(.top, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(.white)
        .presentationBackground(.thinMaterial)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(workspace.saving)
    }

    private var unavailable: [String] {
        helper.models.map(\.id).filter { $0 == team.lead || (team.helpers.count >= 2 && !team.helpers.contains($0)) }
    }

    private func save() {
        var fields: [String: Any] = ["team": team.body]
        if project == nil { fields["id"] = newID }
        Task {
            if await workspace.save("settings", project: project, fields: fields, at: server) { dismiss() }
        }
    }
}

/// En fil kan läggas till via plusknappen utan att en fillista tar plats i samtalet.
struct ProjectFileSheet: View {
    let workspace: CodeWorkspace
    let project: CodeProject
    let server: Server?
    @State private var edited = CodeFile(path: "", text: "")
    @State private var batch: [CodeFile] = []
    @State private var reading = false
    @State private var importing = false
    @State private var replace = false
    @State private var issue: String?
    @Environment(\.dismiss) private var dismiss

    private var selected: [CodeFile] { batch.isEmpty ? [edited] : batch }
    private var duplicates: [String] {
        let names = Set(selected.map { $0.path.lowercased() })
        return (project.files ?? []).filter { names.contains($0.path.lowercased()) }.map(\.path)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetBar(title: "Lägg till filer", ready: !batch.isEmpty || (edited.valid && !edited.text.isEmpty), busy: workspace.saving || reading) {
                    if !duplicates.isEmpty { replace = true }
                    else { save() }
                }
                Button("Välj från telefonen", systemImage: "folder") { importing = true }
                    .buttonStyle(CardButton())
                    .disabled(reading || workspace.saving)
                Text("Välj en eller flera textfiler utan lösenord eller nycklar. Högst 20 filer, 200 000 tecken per fil och 500 000 totalt.")
                    .font(.footnote)
                if let message = issue ?? workspace.problem { Text(message).font(.subheadline.weight(.medium)) }
                if !batch.isEmpty {
                    Text(batch.map(\.path).joined(separator: "\n"))
                        .font(.system(.subheadline, design: .monospaced))
                        .lineSpacing(6)
                } else {
                    singleFile
                }
            }
            .padding(20)
        }
        .sheetPaper()
        .scrollDismissesKeyboard(.interactively)
        .interactiveDismissDisabled(workspace.saving || reading || !batch.isEmpty || !edited.path.isEmpty || !edited.text.isEmpty)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            guard urls.count <= 20 else { issue = "Välj högst 20 filer."; return }
            reading = true
            Task {
                defer { reading = false }
                do {
                    var items: [CodeFile] = []
                    for url in urls { items.append(try await Self.read(url)) }
                    guard Set(items.map { $0.path.lowercased() }).count == items.count else {
                        issue = "Flera filer har samma namn. Välj dem var för sig och ange mappnamn."
                        return
                    }
                    batch = items.count > 1 ? items : []
                    edited = items.count == 1 ? items[0] : CodeFile(path: "", text: "")
                    issue = nil
                } catch { issue = "En fil gick inte att läsa. Välj mindre textfiler i UTF-8 med vanliga filnamn." }
            }
        }
        .alert("Ersätt i projektet?", isPresented: $replace) {
            Button("Avbryt", role: .cancel) {}
            Button("Ersätt", role: .destructive) { save() }
        } message: { Text(duplicates.joined(separator: "\n")) }
    }

    @ViewBuilder private var singleFile: some View {
        TextField("Filnamn, t.ex. Start.swift", text: $edited.path)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(14).background(.white, in: .rect(cornerRadius: 16))
        if !edited.path.isEmpty, !CodeFile.allowed(edited.path) {
            Text("Välj ett vanligt filnamn utan dolda mappar.").font(.footnote)
        }
        TextEditor(text: $edited.text)
            .font(.system(.footnote, design: .monospaced))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .scrollContentBackground(.hidden).frame(minHeight: 300)
            .padding(10).background(.white, in: .rect(cornerRadius: 16))
            .accessibilityLabel("Filinnehåll")
        Text("\(edited.text.utf16.count) av 200 000 tecken").font(.footnote)
    }

    private func save() {
        let replaceNames = duplicates
        let items = selected.map { file in
            let path = replaceNames.first { $0.lowercased() == file.path.lowercased() } ?? file.path
            return CodeFile(path: path, text: file.text)
        }
        let all = (project.files ?? []).filter { !replaceNames.contains($0.path) } + items
        guard all.count <= 20, all.reduce(0, { $0 + $1.text.utf16.count }) <= 500_000 else {
            issue = "Projektet rymmer högst 20 filer och 500 000 tecken."
            return
        }
        issue = nil
        Task {
            if await workspace.save("save", project: project, fields: ["files": items.map(\.body)], at: server) { dismiss() }
        }
    }

    nonisolated private static func read(_ url: URL) async throws -> CodeFile {
        guard CodeFile.allowed(url.lastPathComponent) else { throw CocoaError(.fileReadInvalidFileName) }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 128_001) ?? Data()
        guard data.count <= 128_000,
              let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        let item = CodeFile(path: url.lastPathComponent, text: text)
        guard item.valid else { throw CocoaError(.fileReadCorruptFile) }
        return item
    }
}
