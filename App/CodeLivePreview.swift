import SwiftUI
import WebKit

/// Väljer startfil och packar upp ett Kod-projekt i en tillfällig sandlåda för live-testning.
enum CodeLiveRunner {
    static func entryFile(in files: [CodeFile]?) -> CodeFile? {
        guard let files, !files.isEmpty else { return nil }
        let valid = files.filter { CodeFile.allowed($0.path) }
        if let rootIndex = valid.first(where: { $0.path.lowercased() == "index.html" }) { return rootIndex }
        if let nestedIndex = valid.first(where: { $0.path.lowercased().hasSuffix("/index.html") }) { return nestedIndex }
        if let html = valid.first(where: {
            let lower = $0.path.lowercased()
            return lower.hasSuffix(".html") || lower.hasSuffix(".htm")
        }) { return html }
        return valid.first(where: { $0.path.lowercased().hasSuffix(".svg") })
    }

    static func canRun(_ files: [CodeFile]?) -> Bool {
        entryFile(in: files) != nil
    }

    static func within(_ url: URL, root: URL) -> Bool {
        guard url.isFileURL, root.isFileURL else { return false }
        let folder = root.standardizedFileURL.path
        return url.standardizedFileURL.path.hasPrefix(folder + "/")
    }

    /// Hindrar förhandsvisade sidor från att använda nätet. Endast den lokala kopian ändras.
    static func protectedPage(_ source: String) -> String {
        let policy = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src file: 'unsafe-inline' blob:; style-src file: 'unsafe-inline'; img-src file: data: blob:; font-src file: data:; media-src file: data: blob:; connect-src file:; worker-src blob: file:; base-uri 'none'; form-action 'none'">"#
        var result = source
        let prologue = source.range(of: #"(?i)^\s*<!doctype\s+html\s*>"#, options: .regularExpression)
        result.insert(contentsOf: policy, at: prologue?.upperBound ?? result.startIndex)
        return result
    }

    static func stage(_ files: [CodeFile], entry: CodeFile, protect: Bool = false) throws -> (directory: URL, entryURL: URL) {
        guard CodeFile.allowed(entry.path), files.contains(entry), files.allSatisfy(\.valid) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("butlern-live-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            for file in files {
                let target = dir.appendingPathComponent(file.path)
                guard within(target, root: dir) else { throw CocoaError(.fileWriteInvalidFileName) }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let html = ["html", "htm"].contains(target.pathExtension.lowercased())
                let source = protect && html ? protectedPage(file.text) : file.text
                try Data(source.utf8).write(to: target, options: .withoutOverwriting)
            }
            return (dir, dir.appendingPathComponent(entry.path))
        } catch {
            try? fm.removeItem(at: dir)
            throw error
        }
    }
}

/// En hel version per visning, även om projektet ändras medan arket är öppet.
struct LiveProject: Identifiable {
    let id = UUID()
    let title: String
    let files: [CodeFile]
    let entry: CodeFile

    init?(_ project: CodeProject) {
        guard let files = project.files, let entry = CodeLiveRunner.entryFile(in: files) else { return nil }
        self.title = project.title
        self.files = files
        self.entry = entry
    }
}

struct CodeLiveSheet: View {
    let project: LiveProject
    @Environment(\.dismiss) private var dismiss
    @State private var reloadToken = 0
    @State private var failed = false
    @State private var rules: WKContentRuleList?

    var body: some View {
        NavigationStack {
            Group {
                if failed {
                    ContentUnavailableView("Kunde inte visa projektet", systemImage: "doc.badge.ellipsis",
                        description: Text("Kontrollera startfilen och försök igen."))
                } else if let rules {
                    CodeWebView(project: project, rules: rules, failed: $failed)
                        .id(reloadToken)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView().onAppear { prepareRules() }
                }
            }
            .navigationTitle(project.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        failed = false
                        reloadToken += 1
                        Haptics.tap()
                    } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Ladda om")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Stäng") { dismiss() }
                }
            }
        }
    }

    private func prepareRules() {
        let filter = #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "ButlernLiveOffline1", encodedContentRuleList: filter) { list, _ in
            if let list { rules = list } else { failed = true }
        }
    }
}

private struct CodeWebView: UIViewRepresentable {
    let project: LiveProject
    let rules: WKContentRuleList
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(failed: $failed) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.allowsInlineMediaPlayback = true
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(rules)
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .white
        view.scrollView.backgroundColor = .white
        do {
            let staged = try CodeLiveRunner.stage(project.files, entry: project.entry, protect: true)
            context.coordinator.root = staged.directory
            view.loadFileURL(staged.entryURL, allowingReadAccessTo: staged.directory)
        } catch {
            Task { @MainActor in failed = true }
        }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.stopLoading()
        if let root = coordinator.root { try? FileManager.default.removeItem(at: root) }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var root: URL?
        var failed: Binding<Bool>
        init(failed: Binding<Bool>) { self.failed = failed }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url, let root else { return .cancel }
            return CodeLiveRunner.within(url, root: root) ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { failed.wrappedValue = true }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed.wrappedValue = true }
    }
}
