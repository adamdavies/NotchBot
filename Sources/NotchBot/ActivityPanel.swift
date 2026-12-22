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
        let profile = model.displayedProgression
        let shopping = navigation.page == .wardrobe
        VStack(spacing: 0) {
            if !shopping {
                header(profile)
            }
            ScrollView {
                VStack(spacing: 0) {
                    if shopping {
                        WardrobeView(model: model, character: appearance.character, back: navigation.reset)
                            .id(appearance.character)
                    } else if navigation.page == .today {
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
            .frame(height: min(contentHeight, max(1, maximumHeight - (shopping ? 0 : 133))))
            .scrollBounceBehavior(.basedOnSize)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { resize($0) }
        .background { surface }
        .onChange(of: model.presentedAlert) { _, alert in
            if shopping && alert?.completion == false { navigation.reset() }
        }
        .clipShape(shape)
        .overlay { if contrast == .increased { shape.strokeBorder(.primary) } }
    }

    private func header(_ profile: Progression) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                PanelCompanion(model: model, character: appearance.character)
                VStack(spacing: 8) {
                    HStack {
                        Label {
                            Text("Level \(profile.level)")
                        } icon: {
                            Image(systemName: "bolt.fill").foregroundStyle(.mint)
                        }.font(.headline)
                        Spacer()
                        Text("\(profile.progress) / 10 tasks").font(.callout).monospacedDigit()
                    }
                    GeometryReader { proxy in
                        Capsule().fill(.quaternary)
                            .overlay(alignment: .leading) {
                                Capsule().fill(.mint).frame(width: proxy.size.width * CGFloat(profile.progress) / 10)
                            }
                    }
                    .frame(height: 4)
                    .accessibilityLabel("Level progress")
                    .accessibilityValue("\(profile.progress) of 10 tasks")
                    if model.profileUnavailable {
                        Text("Progress unavailable · Import a backup").font(.caption)
                    } else {
                        Button {
                            if !model.isPreviewing { model.dismissWelcome() }
                            navigation.select(.wardrobe)
                        } label: {
                            HStack {
                                Image(systemName: "circle.hexagongrid.fill").foregroundStyle(.yellow)
                                if model.welcome && !model.isPreviewing {
                                    Text("Welcome! 10 free tokens · Explore Wardrobe")
                                } else if model.rewardLevel != nil && model.presentedAlert?.completion != false {
                                    Text("Level up! +1 token · Wardrobe")
                                } else {
                                    Text("\(profile.balance) \(profile.balance == 1 ? "token" : "tokens") · Wardrobe")
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).font(.callout.weight(.medium))
                    }
                }
            }
            .padding(.horizontal, 22)
            .frame(height: 92)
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
        }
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
