import Foundation
import NotchBotCore
import Testing

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 2
    return calendar
}

/// Local noon on a date in the test calendar.
private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

private func history(_ days: [Date]) -> CompletionHistory {
    var history = CompletionHistory()
    for date in days { history.record(count: 3, on: date, calendar: calendar) }
    return history
}

// 2026-12-14 is a Monday.

@Test func streakCountsConsecutiveWorkingDaysAndSkipsWeekends() {
    let worked = [day(2026, 12, 10), day(2026, 12, 11), day(2026, 12, 14), day(2026, 12, 15)]
    #expect(history(worked).streak(now: day(2026, 12, 15), calendar: calendar) == 4)
}

@Test func anEmptyTodayDoesNotBreakTheStreakButAnEmptyWorkingDayDoes() {
    let worked = [day(2026, 12, 9), day(2026, 12, 11), day(2026, 12, 14)]
    // Tuesday the 15th has nothing yet; Thursday the 10th was missed.
    #expect(history(worked).streak(now: day(2026, 12, 15), calendar: calendar) == 2)
    #expect(history(worked).streak(now: day(2026, 12, 16), calendar: calendar) == 0)
}

@Test func weekendWorkNeitherExtendsNorBreaksTheStreak() {
    let worked = [day(2026, 12, 11), day(2026, 12, 12), day(2026, 12, 14)]
    #expect(history(worked).streak(now: day(2026, 12, 14), calendar: calendar) == 2)
    #expect(history([day(2026, 12, 13)]).streak(now: day(2026, 12, 13), calendar: calendar) == 0)
}

@Test func recordingReplacesTheDayAndPrunesOutsideTheWindow() {
    var history = CompletionHistory()
    let old = day(2026, 1, 5)
    history.record(count: 2, on: old, calendar: calendar)
    history.record(count: 5, on: day(2026, 12, 14), calendar: calendar)
    history.record(count: 6, on: day(2026, 12, 14), calendar: calendar)
    #expect(history.count(on: old, calendar: calendar) == 0)
    #expect(history.counts == ["2026-12-14": 6])
}

@Test func gridEndsWithTheCurrentWeekAndHidesTheFuture() {
    let grid = history([day(2026, 12, 15)]).grid(now: day(2026, 12, 16), calendar: calendar)
    #expect(grid.count == CompletionHistory.weeks)
    #expect(grid.allSatisfy { $0.count == 7 })
    let last = grid[grid.count - 1]
    #expect(last[1]?.count == 3 && last[1]?.level == 4)
    #expect(last[2]?.count == 0)
    #expect(last[3] == nil)
    #expect(last[5] == nil && grid[0][5]?.isWeekend == true)
}

@Test func levelsScaleToTheBusiestDay() {
    #expect(CompletionHistory.level(count: 0, peak: 10) == 0)
    #expect(CompletionHistory.level(count: 1, peak: 10) == 1)
    #expect(CompletionHistory.level(count: 5, peak: 10) == 2)
    #expect(CompletionHistory.level(count: 10, peak: 10) == 4)
}

@Test func preferenceDiscardsMalformedEntries() throws {
    let defaults = try #require(UserDefaults(suiteName: "CompletionHistoryTests-\(UUID())"))
    defaults.set(["2026-12-14": 4, "nonsense": 9, "2026-12-15": -1, "2026-12-16": "x"],
                 forKey: CompletionHistoryPreference.key)
    let loaded = CompletionHistoryPreference.load(from: defaults, now: day(2026, 12, 16), calendar: calendar)
    #expect(loaded.counts == ["2026-12-14": 4])
}
