import XCTest
@testable import Butlern

final class SunWidgetTests: XCTestCase {
    func testSunRisesToMiddayAndStaysVisibleAllDay() {
        let midnight = SunWidgetState.forHour(0)
        let morning = SunWidgetState.forHour(6)
        let noon = SunWidgetState.forHour(12)
        let evening = SunWidgetState.forHour(18)
        let wrap = SunWidgetState.forHour(24)

        XCTAssertEqual(midnight.sunRise, wrap.sunRise, accuracy: 0.0001)
        XCTAssertEqual(morning.sunRise, evening.sunRise, accuracy: 0.0001)
        XCTAssertGreaterThan(noon.sunRise, morning.sunRise)
        XCTAssertGreaterThan(morning.sunRise, midnight.sunRise)

        for minute in stride(from: 0, through: 1440, by: 15) {
            let state = SunWidgetState.forHour(Double(minute) / 60)
            XCTAssertGreaterThanOrEqual(state.sunRise, 0.55)
            XCTAssertLessThanOrEqual(state.sunRise, 1.0)
        }
    }

    func testTimelineCreatesQuarterHourEntriesWithShiftingWaves() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 8, minute: 0))!
        let entries = SunWidgetState.timeline(from: start, steps: 8, minutesPerStep: 15, calendar: calendar)

        XCTAssertEqual(entries.count, 8)
        for index in 1..<entries.count {
            XCTAssertEqual(entries[index].date.timeIntervalSince(entries[index - 1].date), 900, accuracy: 0.1)
            XCTAssertNotEqual(entries[index].wavePhase, entries[index - 1].wavePhase)
        }
    }
}
