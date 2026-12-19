import XCTest
@testable import Butlern

final class LevelWriteTests: XCTestCase {
    @MainActor func testLastTapWinsWithoutDroppingTheOtherField() async {
        let changes = LevelWrites()
        let oldMenu = changes.version
        var sent: [ChatLevel] = []
        var schedule: ChatLevel?
        let chat = changes.save(.vind, for: .chat("a"), from: .bris) { level in
            sent.append(level)
            if level == .vind {
                changes.save(.bris, for: .chat("a"), from: .vind, write: { _ in XCTFail() }, failed: { _, _ in XCTFail() })
                changes.save(.storm, for: .chat("a"), from: .bris, write: { _ in XCTFail() }, failed: { _, _ in XCTFail() })
            }
        } failed: { _, _ in XCTFail() }
        XCTAssertTrue(changes.keepLocal(.chat("a"), since: oldMenu))
        XCTAssertFalse(changes.keepLocal(.schedule("a"), since: oldMenu))
        let other = changes.save(.bris, for: .schedule("a"), from: .storm) { level in
            schedule = level
        } failed: { _, _ in XCTFail() }
        let chatOK = await chat.value
        let scheduleOK = await other.value
        XCTAssertTrue(chatOK && scheduleOK)
        XCTAssertEqual(sent, [.vind, .storm])
        XCTAssertEqual(schedule, .bris)
        XCTAssertNil(changes.saving(.chat("a")))
        XCTAssertTrue(changes.keepLocal(.chat("a"), since: oldMenu))
        XCTAssertFalse(changes.keepLocal(.chat("a"), since: changes.version))
        XCTAssertFalse(changes.keepLocal(.chat("b"), since: oldMenu))
    }

    @MainActor func testRestoreOnlyTheLastLevelTheServerAccepted() async {
        let changes = LevelWrites()
        var restored: ChatLevel?
        let result = changes.save(.vind, for: .schedule("a"), from: .bris) { level in
            if level == .storm { throw ServerError.unreachable }
            changes.save(.storm, for: .schedule("a"), from: .vind, write: { _ in XCTFail() }, failed: { _, _ in XCTFail() })
        } failed: { saved, _ in restored = saved }
        let ok = await result.value
        XCTAssertFalse(ok)
        XCTAssertEqual(restored, .vind)
    }

    @MainActor func testUnpairCancelsUnsentChanges() async {
        let changes = LevelWrites()
        let task = changes.save(.storm, for: .chat("a"), from: .bris, write: { _ in XCTFail() }, failed: { _, _ in XCTFail() })
        changes.cancelAll()
        let ok = await task.value
        XCTAssertFalse(ok)
        XCTAssertNil(changes.saving(.chat("a")))
    }
}
