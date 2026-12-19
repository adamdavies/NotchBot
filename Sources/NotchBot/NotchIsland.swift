import SwiftUI
import NotchBotCore

@MainActor
final class IslandState: ObservableObject {
    struct Playback {
        let action: String
        let start = ProcessInfo.processInfo.systemUptime
        var exiting = false
        var side: Bool { action != "Hover" }
    }

    @Published private(set) var playback: Playback?
    @Published private(set) var expanded = false
    private var hovering = false
    private var end: Task<Void, Never>?
    private var alert: ActivityModel.Alert?

    private func play(_ action: String, exiting: Bool = false) {
        end?.cancel()
        playback = Playback(action: action, exiting: exiting)
        if let manifest = SpriteManifest.shared, let clip = manifest.clips[action], !clip.loop,
           exiting || clip.loopStart == nil {
            let frames = clip.frames - (exiting ? clip.loopEndExclusive ?? 0 : 0)
            end = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(Double(frames) / manifest.fps)) } catch { return }
                self?.cancel()
            }
        }
    }

    func cancel() {
        end?.cancel()
        playback = nil
        alert = nil
    }

    func notify(_ model: ActivityModel) {
        guard !expanded, !hovering else { return }
        if model.previewState == .attention {
            play("Wave")
        } else if let current = model.presentedAlert, current.key == model.notifiedSession {
            alert = current
            play(current.completion ? "Success" : "Wave")
        }
    }

    func reconcile(_ current: ActivityModel.Alert?) {
        if alert != nil, alert != current {
            cancel()
        }
    }

    func hover(_ inside: Bool, model: ActivityModel) {
        guard hovering != inside else { return }
        hovering = inside
        guard !expanded else { return }
        if inside {
            model.acknowledgePresented(alert ?? model.presentedAlert)
            alert = nil
            play("Hover")
        } else if playback?.action == "Hover" {
            play("Hover", exiting: true)
        }
    }

    func open(model: ActivityModel) {
        if !hovering { model.acknowledgePresented(alert ?? model.presentedAlert) }
        expanded = true
        cancel()
    }

    func close() { expanded = false }
}

struct NotchButton: View {
    let model: ActivityModel
    @ObservedObject var state: IslandState
    let toggle: () -> Void

    var body: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
            .fill(.black)
            .onHover { state.hover($0, model: model) }
            .onTapGesture(perform: toggle)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.expanded ? "Hide activity" : "Show activity")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
    }
}

struct NotchIsland: View {
    private struct AlertTimer: Equatable {
        let alert: ActivityModel.Alert?
        let timeout: AlertTimeout
    }

    @ObservedObject var model: ActivityModel
    @ObservedObject var appearance: AppearanceModel
    @ObservedObject var state: IslandState
    let geometry: NotchGeometry
    @Environment(\.accessibilityReduceMotion) private var still

    private var glow: Color? {
        switch model.displayedRobotState {
        case .idle: nil
        case .working: Color(red: 0.4, green: 0.867, blue: 1)
        case .attention: model.presentedAlert?.completion == true
            ? Color(red: 0.412, green: 0.902, blue: 0.69)
            : Color(red: 1, green: 0.792, blue: 0.412)
        }
    }

    var body: some View {
        let height = geometry.coverageHeight
        let timer = AlertTimer(alert: model.presentedAlert, timeout: appearance.alertTimeout)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
        ZStack(alignment: .top) {
            Color.clear
            if appearance.auraEnabled, let glow {
                let strength = appearance.auraIntensity.strength
                TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { context in
                    let pulse = still ? 0 : sin(context.date.timeIntervalSinceReferenceDate * 2)
                    ZStack(alignment: .top) {
                        // Let the light travel along the display edge without extending the stroke.
                        HStack(spacing: 0) {
                            ForEach([false, true], id: \.self) { right in
                                if right { Color.clear.frame(width: geometry.width - 2) }
                                LinearGradient(colors: [glow.opacity(0.42), glow.opacity(0.12), .clear],
                                               startPoint: .top, endPoint: .bottom)
                                    .mask(LinearGradient(colors: [.white, .white.opacity(0.32), .clear],
                                                         startPoint: right ? .leading : .trailing,
                                                         endPoint: right ? .trailing : .leading))
                            }
                        }
                        .frame(height: 36 * strength)
                        shape.stroke(glow, lineWidth: 1.5 * strength)
                            .shadow(color: glow, radius: 7 * strength)
                            .frame(width: geometry.width + 2, height: height + 1)
                    }
                    .opacity((0.78 + pulse * 0.2) * min(1, strength))
                }
            }
            if let playback = state.playback, let manifest = SpriteManifest.shared,
               let clip = manifest.clips[playback.action] {
                let edge = CGFloat(clip.edge ?? 0) / CGFloat(manifest.scale)
                Companion(character: appearance.character, tier: model.displayedCoolnessTier.rawValue,
                          action: playback.action, start: playback.start, exiting: playback.exiting)
                    .id(playback.side)
                    .offset(x: playback.side ? geometry.width / 2 - edge + 21 : 0,
                            y: playback.side ? height / 2 - 21 : height - edge)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
        .task(id: timer) {
            await model.acknowledgeAfterTimeout(timer.alert, timeout: timer.timeout)
        }
        .onChange(of: model.presentedAlert) { _, alert in state.reconcile(alert) }
        .onChange(of: model.attentionSequence) { _, _ in state.notify(model) }
        .onChange(of: model.previewState) { _, preview in
            state.cancel()
            if preview == .attention { state.notify(model) }
        }
    }
}
