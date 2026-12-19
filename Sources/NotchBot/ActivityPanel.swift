import SwiftUI
import NotchBotCore

extension Color {
    static var panelDetail: Color { .primary.opacity(0.82) }
}

struct ActivityPanel: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var appearance: AppearanceModel
    @ObservedObject var navigation: PanelNavigationModel
    let maximumHeight: CGFloat
    let resize: (CGFloat) -> Void
    @State private var contentHeight: CGFloat = 96
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    private let shape = RoundedRectangle(cornerRadius: 29, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                PanelCompanion(model: model, character: appearance.character)
                VStack(spacing: 8) {
                    HStack {
                        Label {
                            Text("Level \(model.displayedCoolnessTier.rawValue)")
                        } icon: {
                            Image(systemName: "bolt.fill").foregroundStyle(.mint)
                        }.font(.headline)
                        Spacer()
                        Text(progressText).font(.callout).monospacedDigit()
                    }
                    GeometryReader { proxy in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.mint).frame(width: proxy.size.width * progress)
                            }
                    }
                    .frame(height: 4)
                    .accessibilityLabel("Level progress")
                    .accessibilityValue(model.previewCoolnessTier == nil ? model.queueCoolnessProgressText : progressText)
                }
            }
            .padding(.horizontal, 22)
            .frame(height: 80)
            Divider()
            HStack {
                if navigation.page == .today {
                    Button { navigation.reset() } label: {
                        Label("Today", systemImage: "chevron.left")
                    }.help("Back to activity")
                    Spacer()
                    Text("\(model.todayCompletedRowCount) completed").foregroundStyle(Color.panelDetail)
                    if model.dailyCostTotal > 0 {
                        Label {
                            Text(model.dailyCostDisplayText)
                        } icon: {
                            Image(systemName: "circle.fill").font(.caption2).foregroundStyle(costColor)
                        }.accessibilityValue(costDescription)
                    }
                } else {
                    Text("Activity").font(.headline)
                    Text("\(model.activeSessions.count)").foregroundStyle(Color.panelDetail).monospacedDigit()
                    Spacer()
                    if !model.activeSessions.isEmpty {
                        Button("Clear All", role: .destructive) { model.clearAllSessions() }
                    }
                    Button { navigation.select(.today) } label: {
                        Label {
                            Text(model.todayPillText)
                        } icon: {
                            Image(systemName: "calendar")
                                .foregroundStyle(model.dailyCostTotal > 0 ? costColor : .primary)
                        }
                    }
                    .help("Show today's completed sessions")
                    .accessibilityValue(costDescription)
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 20)
            .frame(height: 40)
            ScrollView {
                VStack(spacing: 0) {
                    if navigation.page == .today {
                        TodayView(groups: model.displayedSessionsToday, history: model.displayedCompletionHistory)
                    } else {
                        AgentQueueView(model: model)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = ceil($0) }
            }
            .id(navigation.page)
            .frame(height: min(contentHeight, max(1, maximumHeight - 121)))
            .scrollBounceBehavior(.basedOnSize)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { resize($0) }
        .background { surface }
        .clipShape(shape)
        .overlay { if contrast == .increased { shape.strokeBorder(.primary) } }
    }

    @ViewBuilder private var surface: some View {
        if opaque || contrast == .increased {
            shape.fill(Color(nsColor: .windowBackgroundColor))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                Color(nsColor: .windowBackgroundColor).opacity(0.3)
                    .glassEffect(.regular, in: shape)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
    }

    private var fallback: some View {
        WindowMaterial().clipShape(shape).overlay(shape.strokeBorder(.quaternary))
    }

    private var progress: Double {
        guard let tier = model.previewCoolnessTier else { return model.queueCoolnessProgress }
        return tier == .cap ? 1 : 0
    }

    private var progressText: String {
        let tier = model.displayedCoolnessTier
        let count = model.previewCoolnessTier?.threshold ?? model.dailyCompletionCount
        if let next = CoolnessTier(rawValue: tier.rawValue + 1) {
            return "\(count) / \(next.threshold) tasks today"
        }
        return "\(count) today · Max level"
    }

    private var costColor: Color {
        switch model.dailyCostAlertLevel {
        case .normal: .mint
        case .warning: .orange
        case .exceeded: .red
        }
    }

    private var costDescription: String {
        let threshold = model.dailyCostThresholdDisplayText ?? ""
        switch model.dailyCostAlertLevel {
        case .normal: return ""
        case .warning: return "Approaching \(threshold)"
        case .exceeded: return "Passed \(threshold)"
        }
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        return effect
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
