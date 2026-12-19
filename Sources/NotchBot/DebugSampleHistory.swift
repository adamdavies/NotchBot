import Foundation
import NotchBotCore

/// Deterministic sample data for the Debug history preview. Shown only in memory.
enum DebugSampleHistory {
    static func history(now: Date, calendar: Calendar) -> CompletionHistory {
        var history = CompletionHistory()
        let today = calendar.startOfDay(for: now)
        var generator = SplitMix(seed: 21)
        // Oldest first, so each record prunes against a later day and nothing in the window is lost.
        for offset in stride(from: CompletionHistory.retainedDays - 1, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekend = calendar.isDateInWeekend(day)
            // A recent unbroken run of working days, with older gaps so the streak has a start.
            let inStreak = offset < 24
            let roll = generator.next() % 100
            let count: Int
            if weekend {
                count = roll < 25 ? Int(roll % 6) + 1 : 0
            } else if inStreak || roll >= 15 {
                count = Int(generator.next() % 40) + 1
            } else {
                count = 0
            }
            history.record(count: count, on: day.addingTimeInterval(12 * 3_600), calendar: calendar)
        }
        return history
    }

    static func sessions(now: Date, calendar: Calendar) -> [SessionTimelineGroup] {
        let start = calendar.startOfDay(for: now)
        func row(_ id: String, parent: String? = nil, _ title: String, _ source: AgentSource,
                 hour: Double, minutes: Double, cost: Double?) -> CompletedSession {
            let startedAt = start.addingTimeInterval(hour * 3_600)
            return CompletedSession(
                cycleID: CompletedSession.cycleID(source: source, sessionID: id, startedAt: startedAt),
                source: source, sessionID: id, parentSessionID: parent, groupID: parent ?? id, title: title,
                startedAt: startedAt, endedAt: startedAt.addingTimeInterval(minutes * 60), costUSD: cost
            )
        }
        return [
            SessionTimelineGroup(
                parent: row("s4", "Ship history grid", .claude, hour: 15.2, minutes: 42, cost: 1.84),
                subagents: [
                    row("s4a", parent: "s4", "Explore Today layout", .claude, hour: 15.3, minutes: 6, cost: 0.21),
                    row("s4b", parent: "s4", "Review streak rules", .claude, hour: 15.6, minutes: 11, cost: 0.37),
                ]
            ),
            SessionTimelineGroup(parent: row("s3", "Fix Space swipe flash", .claude, hour: 13.5, minutes: 18, cost: 0.62)),
            SessionTimelineGroup(parent: row("s2", "Triage issue #21", .opencode, hour: 11.1, minutes: 9, cost: 0)),
            SessionTimelineGroup(parent: row("s1", "Morning dependency bump", .opencode, hour: 9.25, minutes: 27, cost: nil)),
        ]
    }
}

private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
