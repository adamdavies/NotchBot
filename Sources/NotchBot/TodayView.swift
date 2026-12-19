import NotchBotCore
import SwiftUI

struct TodayView: View {
    let groups: [SessionTimelineGroup]

    var body: some View {
        if groups.isEmpty {
            Text("No completed sessions today").padding(.vertical, 26)
        }
        if let chart = TodaySpendChartData(groups: groups, now: Date()) {
            VStack(spacing: 4) {
                Canvas { context, size in
                    context.scaleBy(x: size.width / TodaySpendChartData.width, y: 1)
                    var path = Path()
                    path.addLines(chart.linePoints)
                    context.stroke(path, with: .color(.mint), lineWidth: 2)
                }.frame(height: TodaySpendChartData.height)
                HStack {
                    ForEach(chart.axisLabels.indices, id: \.self) { i in
                        if i > 0 { Spacer() }
                        Text(chart.axisLabels[i])
                    }
                }.font(.caption).foregroundStyle(Color.panelDetail)
            }
            .padding(.horizontal, 20).padding(.bottom, 10)
            .accessibilityElement(children: .ignore).accessibilityLabel("Cumulative spend today")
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

/// The cumulative-spend line for today, in the mockup's 384×56 box.
///
/// The mockup hard-codes a 9am–3pm window; a real day has to pick its own domain, so it runs from the
/// first session's start to the later of the last end and now. The flat opening and closing segments
/// carry the same meaning they do in the mockup: no spend yet, and no spend since.
struct TodaySpendChartData: Equatable {
    static let width: CGFloat = 384
    static let height: CGFloat = 56
    /// The line peaks at 85% of the box above a 4pt baseline inset, matching the mockup's scaling.
    static let peakFraction: CGFloat = 0.85
    static let baselineInset: CGFloat = 4

    let linePoints: [CGPoint]
    let axisLabels: [String]

    init?(groups: [SessionTimelineGroup], now: Date, calendar: Calendar = .autoupdatingCurrent) {
        let rows = groups.flatMap { [$0.parent] + $0.subagents }
        // Nothing was tracked, so there is no line to draw — only a flat zero that would imply a day
        // of free work. The section is dropped instead, and the panel shrinks to match.
        guard rows.contains(where: { ($0.costUSD ?? 0) > 0 }),
              let domainStart = rows.map(\.startedAt).min(),
              let lastEnd = rows.map(\.endedAt).max() else { return nil }

        // Rounded out to whole hours so the axis reads in clean hours. An instant already on the hour
        // is left where it is rather than pushed forward into an hour that has not happened yet.
        let start = calendar.dateInterval(of: .hour, for: domainStart)?.start ?? domainStart
        let latest = max(lastEnd, now)
        let end = calendar.dateInterval(of: .hour, for: latest)
            .map { $0.start == latest ? latest : $0.end } ?? latest
        let span = end.timeIntervalSince(start)
        guard span > 0 else { return nil }

        var cumulative: Double = 0
        var samples: [(offset: TimeInterval, total: Double)] = [(0, 0)]
        for row in rows.sorted(by: { $0.endedAt < $1.endedAt }) {
            cumulative += row.costUSD ?? 0
            samples.append((row.endedAt.timeIntervalSince(start), cumulative))
        }
        samples.append((span, cumulative))

        let peak = max(cumulative, 0.01)
        linePoints = samples.map { sample in
            CGPoint(
                x: CGFloat(min(1, max(0, sample.offset / span))) * Self.width,
                y: Self.height
                    - CGFloat(sample.total / peak) * Self.height * Self.peakFraction
                    - Self.baselineInset
            )
        }
        axisLabels = [
            Self.hourLabel(start, calendar: calendar),
            Self.hourLabel(start.addingTimeInterval(span / 2), calendar: calendar),
            Self.hourLabel(end, calendar: calendar),
        ]
    }

    /// The area under the line, closed along the bottom of the box.
    var areaPoints: [CGPoint] {
        guard let first = linePoints.first, let last = linePoints.last else { return [] }
        return [CGPoint(x: first.x, y: Self.height)]
            + linePoints
            + [CGPoint(x: last.x, y: Self.height)]
    }

    /// `9am`, `12pm`, `3pm`. The mockup abbreviates to a single letter; the full meridiem reads
    /// unambiguously at a glance and still fits three labels across the plot at 9pt.
    static func hourLabel(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let display = hour % 12 == 0 ? 12 : hour % 12
        return "\(display)\(hour < 12 ? "am" : "pm")"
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
