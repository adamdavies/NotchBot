import Foundation
import NotchBotCore
import Testing
@testable import NotchBot

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    return calendar
}

private let noon = Date(timeIntervalSince1970: 1_780_012_800)

private func todayRow(
    _ sessionID: String,
    source: AgentSource = .claude,
    parent: String? = nil,
    title: String? = nil,
    hour: Int,
    minute: Int = 0,
    minutes: Double,
    cost: Double? = nil
) -> CompletedSession {
    // Whole minutes, so a fractional-hour rounding error cannot shift a formatted clock time.
    let dayStart = calendar.startOfDay(for: noon)
    let startedAt = dayStart.addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60))
    return CompletedSession(
        cycleID: CompletedSession.cycleID(source: source, sessionID: sessionID, startedAt: startedAt),
        source: source,
        sessionID: sessionID,
        parentSessionID: parent,
        groupID: parent ?? sessionID,
        title: title,
        startedAt: startedAt,
        endedAt: startedAt.addingTimeInterval(minutes * 60),
        costUSD: cost
    )
}

// MARK: - Navigation

@Test @MainActor func navigationStartsOnTheQueueAndSwitchesToToday() {
    let navigation = PanelNavigationModel()
    #expect(navigation.page == .queue)

    navigation.select(.today)
    #expect(navigation.page == .today)

    navigation.select(.queue)
    #expect(navigation.page == .queue)
}

@Test @MainActor func closingThePanelReturnsItToTheQueue() {
    let navigation = PanelNavigationModel(page: .today)

    navigation.reset()
    #expect(navigation.page == .queue)
}

@Test @MainActor func eachDisplayNavigatesIndependently() {
    // Two panels, as two displays have: selecting Today on one leaves the other on the queue.
    let first = PanelNavigationModel()
    let second = PanelNavigationModel()

    first.select(.today)

    #expect(first.page == .today)
    #expect(second.page == .queue)
}

// MARK: - Row formatting

@Test func aRowWithoutATitleFallsBackToItsSourceRatherThanAPath() {
    #expect(TodayFormatter.title(for: todayRow("s", hour: 9, minutes: 5)) == "Claude Code")
    #expect(TodayFormatter.title(for: todayRow("s", source: .opencode, hour: 9, minutes: 5)) == "OpenCode")
    #expect(TodayFormatter.title(for: todayRow("c", parent: "p", hour: 9, minutes: 5)) == "Subagent")
    #expect(TodayFormatter.title(for: todayRow("s", title: "Refactor auth", hour: 9, minutes: 5))
        == "Refactor auth")
}

@Test func anAbsentCostReadsAsUntrackedAndAZeroReadsAsFree() {
    #expect(TodayFormatter.cost(for: todayRow("a", hour: 9, minutes: 5)) == "n/a")
    #expect(TodayFormatter.cost(for: todayRow("b", hour: 9, minutes: 5, cost: 0)) == "n/a")
    #expect(TodayFormatter.cost(0.001) == "~$0.00")
    #expect(TodayFormatter.cost(for: todayRow("c", hour: 9, minutes: 5, cost: 1.5)) == "~$1.50")
}

@Test func aTimeRangeShowsTheOpeningMeridiemOnlyWhenItDiffers() {
    let morning = todayRow("a", hour: 9, minute: 14, minutes: 8)
    #expect(TodayFormatter.timeRange(from: morning.startedAt, to: morning.endedAt, calendar: calendar)
        == "9:14–9:22am")

    let afternoon = todayRow("b", hour: 14, minute: 41, minutes: 3)
    #expect(TodayFormatter.timeRange(from: afternoon.startedAt, to: afternoon.endedAt, calendar: calendar)
        == "2:41–2:44pm")

    // Straddling noon is spelled out on both sides so it cannot be misread.
    let straddling = todayRow("c", hour: 11, minute: 50, minutes: 40)
    #expect(TodayFormatter.timeRange(from: straddling.startedAt, to: straddling.endedAt, calendar: calendar)
        == "11:50am–12:30pm")

    // Midnight and noon read as 12, not 0.
    let midnight = todayRow("d", hour: 0, minute: 5, minutes: 5)
    #expect(TodayFormatter.timeRange(from: midnight.startedAt, to: midnight.endedAt, calendar: calendar)
        == "12:05–12:10am")
}

@Test func durationsScaleFromSecondsToHours() {
    #expect(TodayFormatter.duration(0) == "0s")
    #expect(TodayFormatter.duration(-5) == "0s")
    #expect(TodayFormatter.duration(.nan) == "0s")
    #expect(TodayFormatter.duration(45) == "45s")
    #expect(TodayFormatter.duration(59.6) == "1m")
    #expect(TodayFormatter.duration(180) == "3m")
    #expect(TodayFormatter.duration(33 * 60) == "33m")
    #expect(TodayFormatter.duration(3_600) == "1h")
    #expect(TodayFormatter.duration(3_600 + 24 * 60) == "1h 24m")
}

@Test func timingJoinsTheRangeAndDuration() {
    let row = todayRow("a", hour: 14, minute: 41, minutes: 3)
    #expect(TodayFormatter.timing(for: row, calendar: calendar) == "2:41–2:44pm · 3m")
}

