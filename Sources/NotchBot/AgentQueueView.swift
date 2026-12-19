import NotchBotCore
import SwiftUI

struct AgentQueueView: View {
    @ObservedObject var model: ActivityModel

    var body: some View {
        if model.activeSessions.isEmpty {
            Label("No agents running", systemImage: "moon.stars")
                .foregroundStyle(.primary).padding(.vertical, 26)
        }
        ForEach(model.activeSessions) { session in
            Divider().padding(.horizontal, 20)
            SessionRow(model: model, session: session)
                .padding(.leading, session.isSubagent ? 20 : 0)
        }
    }
}

private struct SessionRow: View {
    @ObservedObject var model: ActivityModel
    let session: SessionActivity
    @State private var hovered = false

    private var status: (String, Color) {
        if session.isCompletion { return ("Done", .mint) }
        if session.isAwaitingPermissionResolution { return ("Pending", .orange) }
        switch session.state {
        case .idle: return ("Idle", .secondary)
        case .working: return ("Working", .cyan)
        case .attention: return ("Needs you", .orange)
        }
    }

    var body: some View {
        let source = TodayFormatter.sourceName(session.source)
        let project = session.workingDirectory.map { URL(fileURLWithPath: $0).lastPathComponent }
        let title = session.sessionTitle ?? project ?? source
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button { model.acknowledgeAndFocus(session) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: session.isSubagent ? "arrow.turn.down.right" : "terminal")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).fontWeight(.semibold)
                            let metadata = [source, project].compactMap { $0 }.filter { $0 != title }
                            if !metadata.isEmpty {
                                Text(metadata.joined(separator: " · ")).foregroundStyle(Color.panelDetail).font(.callout)
                            }
                            if let activity = session.activityDescription {
                                Text(activity).font(.callout).lineLimit(2)
                            }
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 3) {
                            HStack(spacing: 5) {
                                Circle().fill(status.1).frame(width: 7, height: 7)
                                Text(status.0).fontWeight(.medium)
                            }
                            if !session.isSubagent, let cost = session.costUSD, cost > 0 {
                                Text(String(format: "~$%.2f", cost)).foregroundStyle(Color.panelDetail)
                            }
                        }.font(.callout).fixedSize()
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Focus terminal")
                Button { model.clear(session) } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear \(title) from queue")
            }
            if let value = session.contextUsedPercentage, ContextMeter.isVisible(value) {
                HStack {
                    ProgressView(value: ContextMeter.fillFraction(for: value)).tint(ContextMeter.tint(for: value))
                    Text(ContextMeter.label(for: value)).font(.caption).foregroundStyle(Color.panelDetail)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ContextMeter.accessibilityValue(for: value))
            }
            if session.state == .attention || session.isAwaitingPermissionResolution {
                HStack {
                    if let reason = session.reason { Text(reason) }
                    if session.pendingRequestCount > 1 { Text("· \(session.pendingRequestCount) requests") }
                }.font(.callout)
            }
            if let permission = session.permission {
                Text(permission.summary).fontWeight(.medium)
                if let context = permission.context {
                    Text(context).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
                HStack {
                    Button("Allow Once") { model.respond(to: permission, for: session, with: .allowOnce) }
                        .buttonStyle(.borderedProminent)
                    if permission.canAlwaysAllow {
                        Button("Always") { model.respond(to: permission, for: session, with: .alwaysAllow) }
                    }
                    Button("Decline", role: .destructive) { model.respond(to: permission, for: session, with: .decline) }
                }
            }
        }
        .padding(10)
        .background(.primary.opacity(hovered ? 0.07 : 0), in: .rect(cornerRadius: 14))
        .onHover { hovered = $0 }
        .padding(.horizontal, 10)
    }
}

enum ContextMeter {
    static let visibilityThreshold: Double = 50
    static let warningThreshold: Double = 75
    static let strongWarningThreshold: Double = 90

    static func isVisible(_ percentage: Double?) -> Bool {
        guard let percentage, percentage.isFinite else { return false }
        return percentage >= visibilityThreshold
    }

    static func tint(for percentage: Double) -> Color {
        if percentage >= strongWarningThreshold {
            return Color(red: 0.885, green: 0.285, blue: 0.280)
        }
        if percentage >= warningThreshold {
            return Color(red: 0.958, green: 0.499, blue: 0.276)
        }
        return Color(red: 0.298, green: 0.620, blue: 0.637)
    }

    /// The bar uses the unrounded value; only the text rounds, so a 74.6 reading cannot show "75%"
    /// next to a fill that is still in the neutral band.
    static func fillFraction(for percentage: Double) -> Double {
        min(1, max(0, percentage / 100))
    }

    static func label(for percentage: Double) -> String {
        "\(Int(percentage.rounded()))% ctx"
    }

    static func accessibilityValue(for percentage: Double) -> String {
        "\(Int(percentage.rounded()))% context used"
    }
}
