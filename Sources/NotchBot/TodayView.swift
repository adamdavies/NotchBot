import NotchBotCore
import SwiftUI

struct TodayView: View {
    let groups: [SessionTimelineGroup]
    let history: CompletionHistory

    var body: some View {
        HistoryGrid(history: history, now: Date())
            .padding(.horizontal, 20).padding(.bottom, 10)
        if groups.isEmpty {
            Text("No completed sessions today").padding(.vertical, 26)
        }
        ForEach(groups) { group in
            Divider().padding(.horizontal, 20)
            row(group.parent)
            ForEach(group.subagents) { child in row(child).padding(.leading, 20) }
        }
    }

    private func row(_ session: CompletedSession) -> some View {
        HStack {
            Image(systemName: session.isSubagent ? "arrow.turn.down.right" : "checkmark.circle")
                .foregroundStyle(.mint)
            VStack(alignment: .leading, spacing: 4) {
                Text(TodayFormatter.title(for: session)).fontWeight(.medium)
                Text("\(TodayFormatter.sourceName(session.source)) · \(TodayFormatter.timing(for: session))")
                    .font(.callout).foregroundStyle(Color.panelDetail)
            }
            Spacer()
            Text(TodayFormatter.cost(for: session)).font(.callout).foregroundStyle(Color.panelDetail)
        }
        .lineLimit(1)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

/// The working-day streak above a GitHub-style grid of daily top-level completions.
struct HistoryGrid: View {
    let history: CompletionHistory
    let now: Date
    var calendar: Calendar = .autoupdatingCurrent
    /// The dot under the pointer. Shown in the streak line instead of a system tooltip, which
    /// would open behind the panel's window level and only after the usual tooltip delay.
    @State private var hovered: CompletionHistoryCell?

    var body: some View {
        let columns = history.grid(now: now, calendar: calendar)
        let streak = history.streak(now: now, calendar: calendar)
        let today = history.count(on: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // Only the flame carries the colour: orange text is too faint on the light surface.
                Label {
                    Text(TodayFormatter.streak(streak))
                        .foregroundStyle(streak > 0 ? Color.primary : Color.panelDetail)
                } icon: {
                    Image(systemName: "flame.fill")
                        .foregroundStyle(streak > 0 ? Color.orange : Color.panelDetail)
                }
                Spacer()
                Text(hovered.map { TodayFormatter.historyTooltip($0, calendar: calendar) } ?? "\(today) today")
                    .foregroundStyle(Color.panelDetail).monospacedDigit()
            }
            .font(.callout.weight(.medium))
            HStack(spacing: 3) {
                ForEach(columns.indices, id: \.self) { week in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { day in
                            dot(columns[week][day])
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Completions over the last \(CompletionHistory.weeks) weeks")
        }
    }

    @ViewBuilder private func dot(_ cell: CompletionHistoryCell?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2.5)
        if let cell {
            shape.fill(Self.color(level: cell.level))
                .opacity(cell.isWeekend && cell.level == 0 ? 0.45 : 1)
                .overlay {
                    // A quiet outline marks today without competing with the activity shading.
                    if calendar.isDate(cell.date, inSameDayAs: now) {
                        RoundedRectangle(cornerRadius: 3.5).inset(by: -1.5)
                            .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                    }
                }
                .frame(width: 11.5, height: 11.5)
                .contentShape(Rectangle().inset(by: -1.5))
                .onHover { inside in
                    if inside { hovered = cell } else if hovered == cell { hovered = nil }
                }
        } else {
            Color.clear.frame(width: 11.5, height: 11.5)
        }
    }

    static func color(level: Int) -> Color {
        level == 0 ? Color.primary.opacity(0.1) : Color.mint.opacity([0.3, 0.5, 0.75, 1][min(3, level - 1)])
    }
}

/// Presentation strings for Today's rows. Kept out of the views so the formats are directly testable.
enum TodayFormatter {
    static func sourceName(_ source: AgentSource) -> String {
        switch source {
        case .claude: "Claude Code"
        case .opencode: "OpenCode"
        case .preview: "Preview"
        }
    }

    /// Titles are the only presentation text the timeline persists. A row without one falls back to
    /// its source, because the working directory that names a live queue row is deliberately not
    /// stored.
    static func title(for session: CompletedSession) -> String {
        session.title ?? (session.isSubagent ? "Subagent" : sourceName(session.source))
    }

    /// A cycle with no observed cost reads "n/a", like a tracked zero: neither has a price to show.
    static func cost(for session: CompletedSession) -> String {
        guard let cost = session.costUSD else { return "n/a" }
        return Self.cost(cost)
    }

    /// A tracked zero is "n/a": the provider reported usage but priced none of it, as
    /// subscription and OAuth providers do.
    static func cost(_ cost: Double) -> String {
        cost == 0 ? "n/a" : String(format: "~$%.2f", cost)
    }

    static func streak(_ days: Int) -> String {
        "\(days) working-day streak"
    }

    static func historyTooltip(_ cell: CompletionHistoryCell, calendar: Calendar = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let runs = cell.count == 1 ? "1 completion" : "\(cell.count) completions"
        return "\(runs) · \(formatter.string(from: cell.date))"
    }

    static func timing(for session: CompletedSession, calendar: Calendar = .autoupdatingCurrent) -> String {
        "\(timeRange(from: session.startedAt, to: session.endedAt, calendar: calendar)) · \(duration(session.duration))"
    }

    /// `2:41–2:44pm`. The opening meridiem is shown only when it differs from the closing one, so a
    /// range that straddles noon stays unambiguous without adding noise to one that does not.
    static func timeRange(from start: Date, to end: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let startMeridiem = meridiem(start, calendar: calendar)
        let endMeridiem = meridiem(end, calendar: calendar)
        let opening = clockText(start, calendar: calendar)
            + (startMeridiem == endMeridiem ? "" : startMeridiem)
        return "\(opening)–\(clockText(end, calendar: calendar))\(endMeridiem)"
    }

    static func duration(_ interval: TimeInterval) -> String {
        guard interval.isFinite, interval > 0 else { return "0s" }
        let seconds = Int(interval.rounded())
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
    }

    private static func clockText(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let hour = components.hour ?? 0
        let display = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d", display, components.minute ?? 0)
    }

    private static func meridiem(_ date: Date, calendar: Calendar) -> String {
        calendar.component(.hour, from: date) < 12 ? "am" : "pm"
    }
}
