import Foundation

/// Räknar ut solens höjd och vågornas fas för hemskärmswidgeten utifrån tiden på dygnet.
struct SunWidgetState: Equatable, Sendable {
    let date: Date
    /// Hur mycket av den röda solen som syns ovanför horisonten (0,56 på natten upp till 0,95 mitt på dagen).
    let sunRise: Double
    /// Vågornas förskjutning i radianer, så de glider ett litet steg vid varje uppdatering.
    let wavePhase: Double

    /// Stilla standardläge som matchar app-ikonen exakt dygnet runt.
    static var fixed: SunWidgetState {
        SunWidgetState(date: Date(), sunRise: 0.88, wavePhase: 0)
    }

    static func at(_ date: Date, calendar: Calendar = .current) -> SunWidgetState {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3600
        return forHour(hour, date: date)
    }

    static func forHour(_ hour: Double, date: Date = Date()) -> SunWidgetState {
        let wrapped = hour.truncatingRemainder(dividingBy: 24)
        let clock = wrapped < 0 ? wrapped + 24 : wrapped
        // 0 vid midnatt, 0,5 vid 06 och 18, 1,0 vid 12.
        let dayCurve = 0.5 - 0.5 * cos(clock / 24 * 2 * .pi)
        let sunRise = 0.56 + 0.39 * dayCurve
        let wavePhase = (clock * 4) * 0.55
        return SunWidgetState(date: date, sunRise: sunRise, wavePhase: wavePhase)
    }

    static func timeline(
        from start: Date,
        steps: Int = 24,
        minutesPerStep: Int = 15,
        calendar: Calendar = .current
    ) -> [SunWidgetState] {
        let count = max(1, steps)
        let interval = TimeInterval(max(1, minutesPerStep) * 60)
        return (0..<count).map { index in
            let when = start.addingTimeInterval(Double(index) * interval)
            return at(when, calendar: calendar)
        }
    }
}
