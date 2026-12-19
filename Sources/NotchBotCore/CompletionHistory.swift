import Foundation

/// Per-day top-level completion counts behind the Today streak and dot grid.
///
/// The count for a day is the same aggregate that drives daily coolness, so this adds a local date
/// and an integer per day and nothing else. Retention is bounded to the grid's window.
public struct CompletionHistory: Equatable, Sendable {
    /// 26 weeks, the width of the grid.
    public static let weeks = 26
    public static let retainedDays = weeks * 7

    /// Keyed by `yyyy-MM-dd` in the local calendar. Days with no completions are not stored.
    public private(set) var counts: [String: Int]

    public init(counts: [String: Int] = [:]) {
        self.counts = counts.filter { Self.isValidKey($0.key) && $0.value > 0 }
    }

    public func count(on date: Date, calendar: Calendar) -> Int {
        counts[Self.key(for: date, calendar: calendar)] ?? 0
    }

    /// Records the day's running total, replacing what was there, and drops days outside the window.
    public mutating func record(count: Int, on date: Date, calendar: Calendar) {
        let key = Self.key(for: date, calendar: calendar)
        counts[key] = count > 0 ? count : nil
        prune(now: date, calendar: calendar)
    }

    public mutating func prune(now: Date, calendar: Calendar) {
        guard let oldest = calendar.date(
            byAdding: .day, value: -(Self.retainedDays - 1), to: calendar.startOfDay(for: now)
        ) else { return }
        let cutoff = Self.key(for: oldest, calendar: calendar)
        counts = counts.filter { $0.key >= cutoff }
    }

    /// Consecutive working days with at least one completion, ending today.
    ///
    /// Weekends neither extend nor break the streak. Today, while still empty, does not break it
    /// either: the day is not over yet.
    public func streak(now: Date, calendar: Calendar) -> Int {
        var day = calendar.startOfDay(for: now)
        var streak = 0
        var isToday = true
        for _ in 0..<Self.retainedDays {
            if !calendar.isDateInWeekend(day) {
                if count(on: day, calendar: calendar) > 0 {
                    streak += 1
                } else if !isToday {
                    break
                }
            }
            isToday = false
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    /// Columns of seven days, oldest week first, each starting on the calendar's first weekday.
    /// The last column is the current week; its days after today are `nil`.
    public func grid(now: Date, calendar: Calendar) -> [[CompletionHistoryCell?]] {
        let today = calendar.startOfDay(for: now)
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let firstWeek = calendar.date(byAdding: .day, value: -7 * (Self.weeks - 1), to: thisWeek)
        else { return [] }
        let peak = max(1, counts.values.max() ?? 1)
        return (0..<Self.weeks).map { week in
            (0..<7).map { offset in
                guard let day = calendar.date(byAdding: .day, value: week * 7 + offset, to: firstWeek),
                      day <= today else { return nil }
                let count = count(on: day, calendar: calendar)
                return CompletionHistoryCell(
                    date: day,
                    count: count,
                    level: Self.level(count: count, peak: peak),
                    isWeekend: calendar.isDateInWeekend(day)
                )
            }
        }
    }

    /// 0 for an empty day, otherwise 1–4 relative to the busiest day in the window, as GitHub does.
    public static func level(count: Int, peak: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(4, max(1, Int((Double(count) / Double(max(1, peak)) * 4).rounded(.up))))
    }

    public static func key(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func isValidKey(_ key: String) -> Bool {
        key.utf8.count == 10 && key.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }
}

public struct CompletionHistoryCell: Equatable, Sendable {
    public let date: Date
    public let count: Int
    public let level: Int
    public let isWeekend: Bool
}

public enum CompletionHistoryPreference {
    public static let key = "completionHistory"

    public static func load(from defaults: UserDefaults, now: Date, calendar: Calendar) -> CompletionHistory {
        let raw = defaults.dictionary(forKey: key) ?? [:]
        var history = CompletionHistory(counts: raw.compactMapValues { $0 as? Int })
        history.prune(now: now, calendar: calendar)
        return history
    }

    public static func save(_ history: CompletionHistory, to defaults: UserDefaults) {
        defaults.set(history.counts, forKey: key)
    }
}
