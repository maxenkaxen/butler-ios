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

    static func stage(_ files: [CodeFile], entry: CodeFile) throws -> (directory: URL, entryURL: URL) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("butlern-live-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for file in files where CodeFile.allowed(file.path) {
            let target = dir.appendingPathComponent(file.path)
            let parent = target.deletingLastPathComponent()
            if parent.path != dir.path {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            try Data(file.text.utf8).write(to: target, options: .atomic)
        }
        return (dir, dir.appendingPathComponent(entry.path))
    }
}

/// Kör ett Kod-projekt interaktivt med full JavaScript och touch i en lokal sandlåda utan extern nätåtkomst.
struct CodeLiveSheet: View {
    let title: String
    let files: [CodeFile]
    let entry: CodeFile
    @Environment(\.dismiss) private var dismiss
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            CodeWebView(files: files, entry: entry, reloadToken: reloadToken)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            reloadToken += 1
                            Haptics.tap()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Ladda om")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Stäng") { dismiss() }
                    }
                }
        }
    }
}

private struct CodeWebView: UIViewRepresentable {
    let files: [CodeFile]
    let entry: CodeFile
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()

        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        context.coordinator.load(files: files, entry: entry, into: view)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastToken != reloadToken || context.coordinator.lastEntry != entry.path || context.coordinator.lastCount != files.count {
            context.coordinator.lastToken = reloadToken
            context.coordinator.load(files: files, entry: entry, into: uiView)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastToken = 0
        var lastEntry = ""
        var lastCount = -1
        private var stagedDir: URL?

        deinit {
            if let stagedDir { try? FileManager.default.removeItem(at: stagedDir) }
        }

        func load(files: [CodeFile], entry: CodeFile, into webView: WKWebView) {
            if let old = stagedDir { try? FileManager.default.removeItem(at: old) }
            stagedDir = nil
            lastEntry = entry.path
            lastCount = files.count
            guard let staged = try? CodeLiveRunner.stage(files, entry: entry) else { return }
            stagedDir = staged.directory
            webView.loadFileURL(staged.entryURL, allowingReadAccessTo: staged.directory)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            if url.isFileURL, let root = stagedDir?.standardizedFileURL.path, url.standardizedFileURL.path.hasPrefix(root) {
                return .allow
            }
            if let scheme = url.scheme?.lowercased(), scheme == "about" || scheme == "data" || scheme == "blob" {
                return .allow
            }
            return .cancel
        }
    }
}
