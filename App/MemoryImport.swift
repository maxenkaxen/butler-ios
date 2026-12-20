import Foundation
import SwiftUI
import UniformTypeIdentifiers

private enum MemoryImportFileError: Error {
    case notUTF8
    case tooBig
}

/// Ark för att importera minnen från en annan AI och godkänna dem innan de sparas.
struct MemoryImportView: View {
    private enum Source: String, CaseIterable, Identifiable {
        case chatgpt
        case gemini
        case claude
        case annat

        var id: String { rawValue }

        var title: String {
            switch self {
            case .chatgpt: "ChatGPT"
            case .gemini: "Gemini"
            case .claude: "Claude"
            case .annat: "Annat"
            }
        }

        var instruction: String {
            switch self {
            case .chatgpt: "Inställningar → Anpassning → Minne → Hantera. Markera allt och kopiera."
            case .gemini: "Inställningar → Sparad info. Kopiera listan."
            case .claude: "Inställningar → Funktioner → Minne. Kopiera texten."
            case .annat: "Klistra in vad som helst om dig."
            }
        }
    }

    private let overrideServer: Server?

    @Environment(\.dismiss) private var dismiss
    @State private var current: MemoryImport?
    @State private var loading = true
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var savedMessage: String?
    @State private var source: Source = .chatgpt
    @State private var text = ""
    @State private var selected: Set<Int> = []
    @State private var pickingFile = false
    @State private var confirmingDiscard = false

    init(server: Server? = nil) {
        self.overrideServer = server
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func currentServer() -> Server? {
        overrideServer ?? Keychain.load()
    }

    private func undecidedItems(in item: MemoryImport) -> [MemoryImportItem] {
        item.items.filter { $0.decision == nil }
    }

    /// Förvalt: bara nya fakta. Sådant som ersätter något Butlern vet, och önskemål om hur han ska bete sig, väljer Max själv.
    private func preselected(_ row: MemoryImportItem) -> Bool {
        row.kind == "ny" && row.topic != "önskemål"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                }
                content
            }
            .navigationTitle("Importera minnen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Klar") { dismiss() }
                }
            }
        }
        .task { await refresh(initial: true) }
        .fileImporter(
            isPresented: $pickingFile,
            allowedContentTypes: [.plainText, .json, .text]
        ) { result in
            handleFile(result)
        }
        .confirmationDialog(
            "Släng importen?",
            isPresented: $confirmingDiscard,
            titleVisibility: .visible
        ) {
            Button("Släng importen", role: .destructive) {
                if let id = current?.id { discard(id) }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("De granskade minnena sparas inte.")
        }
    }

    @ViewBuilder private var content: some View {
        if let savedMessage {
            savedView(savedMessage)
        } else if loading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let current, current.status == "läser" {
            readingView
        } else if let current, current.status == "granska" {
            reviewView(current)
        } else if let current, current.status == "fel" {
            failedView(current)
        } else {
            emptyView
        }
    }

    private func savedView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text(message)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .task {
            do {
                try await Task.sleep(for: .seconds(1.5))
                dismiss()
            } catch {}
        }
    }

    private var emptyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Källa", selection: $source) {
                    ForEach(Source.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Text(source.instruction)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .frame(minHeight: 200)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                    if text.isEmpty {
                        Text("Klistra in här")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))

                HStack(spacing: 12) {
                    Button("Välj fil", systemImage: "doc") {
                        pickingFile = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(busy)

                    Spacer()

                    Button {
                        startImport()
                    } label: {
                        if busy {
                            ProgressView()
                        } else {
                            Text("Importera")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmedText.count < 20 || busy)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var readingView: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Läser dina minnen … det tar någon minut.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .task { await pollWhileReading() }
    }

    private func reviewView(_ item: MemoryImport) -> some View {
        let rows = undecidedItems(in: item)
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(rows.count) nya saker")
                    .font(.headline)
                if item.known > 0 {
                    Text("\(item.known) visste Butlern redan")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !rows.isEmpty {
                    let all = rows.allSatisfy { selected.contains($0.id) }
                    Button(all ? "Välj inga" : "Välj alla") {
                        selected = all ? [] : Set(rows.map(\.id))
                    }
                    .font(.subheadline)
                    .disabled(busy)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 12)

            List {
                if rows.isEmpty {
                    Text("Inget nytt att spara.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(rows) { row in
                        reviewRow(row)
                    }
                }
            }

            VStack(spacing: 10) {
                Button {
                    saveDecisions(for: item)
                } label: {
                    if busy {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Spara valda")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(rows.isEmpty || busy)

                Button("Släng importen", role: .destructive) {
                    confirmingDiscard = true
                }
                .disabled(busy)
            }
            .padding()
        }
    }

    private func reviewRow(_ row: MemoryImportItem) -> some View {
        let isSelected = selected.contains(row.id)
        return Button {
            if isSelected {
                selected.remove(row.id)
            } else {
                selected.insert(row.id)
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.text)
                        .foregroundStyle(.primary)
                    Text(row.topic)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if row.kind == "motsäger", let factText = row.factText, !factText.isEmpty {
                        Text("Ersätter: \(factText)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func failedView(_ item: MemoryImport) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(item.error ?? "Importen misslyckades.")
                .multilineTextAlignment(.center)
            Button("Försök igen") {
                discard(item.id)
            }
            .buttonStyle(.borderedProminent)
            .disabled(busy)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func refresh(initial: Bool) async {
        if initial { loading = true }
        defer { if initial { loading = false } }
        guard let server = currentServer() else {
            errorMessage = "Inte ansluten till servern."
            return
        }
        do {
            let fetched = try await server.memoryImport()
            guard !Task.isCancelled else { return }
            apply(fetched)
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = Self.words(for: error)
        }
    }

    private func pollWhileReading() async {
        while !Task.isCancelled, current?.status == "läser" {
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
            guard !Task.isCancelled, current?.status == "läser" else { return }
            await refresh(initial: false)
        }
    }

    private func apply(_ fetched: MemoryImport?) {
        let previousId = current?.id
        let previousStatus = current?.status
        current = fetched
        if let fetched, fetched.status == "granska",
           previousId != fetched.id || previousStatus != "granska" {
            selected = Set(undecidedItems(in: fetched).filter(preselected).map(\.id))
        } else if fetched == nil || fetched?.status != "granska" {
            selected = []
        }
    }

    private func startImport() {
        let content = trimmedText
        guard content.count >= 20, !busy else { return }
        guard let server = currentServer() else {
            errorMessage = "Inte ansluten till servern."
            return
        }
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                let id = try await server.startImport(source: source.rawValue, text: content)
                current = MemoryImport(
                    id: id,
                    ts: Int(Date.now.timeIntervalSince1970 * 1000),
                    source: source.rawValue,
                    status: "läser",
                    error: nil,
                    known: 0,
                    items: []
                )
                text = ""
            } catch {
                errorMessage = Self.words(for: error)
            }
        }
    }

    private func saveDecisions(for item: MemoryImport) {
        guard !busy else { return }
        guard let server = currentServer() else {
            errorMessage = "Inte ansluten till servern."
            return
        }
        let rows = undecidedItems(in: item)
        let decisions: [(id: Int, ja: Bool)] = rows.map { (id: $0.id, ja: selected.contains($0.id)) }
        let savedCount = decisions.filter { $0.ja }.count
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await server.decideImport(item.id, items: decisions)
                current = nil
                selected = []
                savedMessage = "Sparat: \(savedCount) nya minnen"
            } catch {
                errorMessage = Self.words(for: error)
            }
        }
    }

    private func discard(_ id: Int) {
        guard !busy else { return }
        guard let server = currentServer() else {
            errorMessage = "Inte ansluten till servern."
            return
        }
        busy = true
        errorMessage = nil
        Task {
            defer { busy = false }
            do {
                try await server.discardImport(id)
                current = nil
                selected = []
            } catch {
                errorMessage = Self.words(for: error)
            }
        }
    }

    private func handleFile(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            Task {
                do {
                    let loaded = try await Task.detached(priority: .userInitiated) {
                        let allowed = url.startAccessingSecurityScopedResource()
                        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                        if size > 1_000_000 { throw MemoryImportFileError.tooBig }
                        let data = try Data(contentsOf: url)
                        guard let content = String(data: data, encoding: .utf8) else {
                            throw MemoryImportFileError.notUTF8
                        }
                        return content
                    }.value
                    text = loaded
                    errorMessage = nil
                } catch MemoryImportFileError.tooBig {
                    errorMessage = "Filen är för stor. Kopiera bara minnesdelen och klistra in den."
                } catch is MemoryImportFileError {
                    errorMessage = "Filen kunde inte läsas som text (UTF-8)."
                } catch {
                    errorMessage = "Det gick inte att läsa filen."
                }
            }
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled {
                errorMessage = "Det gick inte att öppna filen."
            }
        }
    }

    private static func words(for error: Error) -> String {
        switch error {
        case ServerError.refused(let reason): reason
        case ServerError.missing: "Importen finns inte längre."
        case ServerError.login: "Länken gäller inte längre."
        default: "Når inte Butlern. Är Tailscale på?"
        }
    }
}
