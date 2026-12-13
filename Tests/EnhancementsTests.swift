import XCTest
@testable import Butlern

final class EnhancementsTests: XCTestCase {
    func testCallVoiceMapsServerNamesAndDefaults() {
        XCTAssertEqual(CallVoice.mattias.serverName, "mattias")
        XCTAssertEqual(CallVoice.sofie.serverName, "sofie")
        XCTAssertNil(CallVoice.phone.serverName)
        XCTAssertEqual(CallVoice.allCases.count, 3)
    }

    func testComposerInsetsProgressTracksKeyboardSmoothly() {
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 0), 0, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 34), 0, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 114), 0.5, accuracy: 0.001)
        XCTAssertEqual(ComposerInsets.progress(bottomInset: 336), 1, accuracy: 0.001)
    }

    func testCodeLiveRunnerSelectsBestEntryAndStagesSandboxFiles() throws {
        let css = CodeFile(path: "css/style.css", text: "body { color: white; }")
        let subIndex = CodeFile(path: "demo/index.html", text: "<h1>Sub</h1>")
        let rootIndex = CodeFile(path: "index.html", text: "<h1>Root</h1>")
        let svg = CodeFile(path: "icon.svg", text: "<svg></svg>")

        XCTAssertNil(CodeLiveRunner.entryFile(in: [css]))
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, svg])?.path, "icon.svg")
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, svg, subIndex])?.path, "demo/index.html")
        XCTAssertEqual(CodeLiveRunner.entryFile(in: [css, subIndex, rootIndex])?.path, "index.html")

        let staged = try CodeLiveRunner.stage([css, rootIndex], entry: rootIndex)
        defer { try? FileManager.default.removeItem(at: staged.directory) }
        XCTAssertEqual(try String(contentsOf: staged.entryURL, encoding: .utf8), "<h1>Root</h1>")
        let stagedCss = staged.directory.appendingPathComponent("css/style.css")
        XCTAssertEqual(try String(contentsOf: stagedCss, encoding: .utf8), "body { color: white; }")
    }
}
