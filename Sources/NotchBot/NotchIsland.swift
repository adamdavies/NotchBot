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
    /// Whether the pointer is over the notch now. A rebuilt or reordered panel can drop the
    /// hover exit event, so `notify` checks this rather than trust a stale `hovering` flag.
    var pointerOverNotch: () -> Bool = { true }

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
        if hovering, !pointerOverNotch() { hovering = false }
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

/// Hosts `content` in its own layer and pulses that layer's opacity with Core Animation.
/// The render server interpolates every frame, so SwiftUI lays out and draws the content
/// only when it changes rather than on each display refresh.
struct LayerPulse<Content: View>: NSViewRepresentable {
    /// The opacity range of the pulse; equal bounds hold a steady opacity.
    let opacity: ClosedRange<Double>
    /// Seconds to travel from one bound to the other.
    let halfPeriod: Double
    @ViewBuilder let content: Content

    final class Coordinator {
        var applied: ClosedRange<Double>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        (container.subviews.first as? NSHostingView<Content>)?.rootView = content
        guard let layer = container.layer, context.coordinator.applied != opacity else { return }
        context.coordinator.applied = opacity
        layer.removeAnimation(forKey: "pulse")
        layer.opacity = Float((opacity.lowerBound + opacity.upperBound) / 2)
        guard opacity.lowerBound < opacity.upperBound else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = opacity.lowerBound
        pulse.toValue = opacity.upperBound
        pulse.duration = halfPeriod
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "pulse")
    }
}

struct NotchButton: View {
    let model: ActivityModel
    @ObservedObject var state: IslandState
    @ObservedObject var appearance: AppearanceModel
    let geometry: NotchGeometry
    let resize: (NSRect) -> Void
    let toggle: () -> Void

    private var pinned: Bool { appearance.alwaysVisible && !state.expanded && geometry.coverageHeight > 0 }
    var buttonFrame: NSRect { geometry.buttonFrame(pinned: pinned) }

    var body: some View {
        HStack(spacing: geometry.miniGap) {
            if pinned {
                MiniCompanion(model: model, character: appearance.character, playback: state.playback,
                              geometry: geometry)
            }
            UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
                .fill(.black)
                .frame(width: geometry.width)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: buttonFrame.width, height: buttonFrame.height)
        .onChange(of: buttonFrame) { _, frame in resize(frame) }
        .contentShape(Rectangle())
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
        let preview: Bool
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
        let timer = AlertTimer(alert: model.presentedAlert, timeout: appearance.alertTimeout,
                               preview: model.previewState == .attention)
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12)
        ZStack(alignment: .top) {
            Color.clear
            if appearance.auraEnabled, let glow {
                let strength = appearance.auraIntensity.strength
                let level = min(1, strength)
                // Core Animation drives the pulse, so the glow is drawn once instead of every frame.
                LayerPulse(opacity: (still ? 0.78 : 0.58) * level...(still ? 0.78 : 0.98) * level,
                           halfPeriod: .pi / 2) {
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
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            if !appearance.alwaysVisible, let playback = state.playback, let manifest = SpriteManifest.shared,
               let clip = manifest.clips[playback.action] {
                let edge = CGFloat(clip.edge ?? 0) / CGFloat(manifest.scale)
                Companion(character: appearance.character, outfit: model.displayedProgression.outfit(for: appearance.character),
                          action: playback.action, start: playback.start, exiting: playback.exiting)
                    .id(playback.side)
                    .offset(x: playback.side ? geometry.width / 2 - edge + 21 : 0,
                            y: playback.side ? height / 2 - 21 : height - edge)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
        .overlay(alignment: .bottom) {
            if let level = model.rewardLevel, !state.expanded, model.presentedAlert?.completion != false,
               state.playback?.action != "Hover" {
                Label("Level \(level) · +1 token", systemImage: "bolt.fill")
                    .font(.headline).padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .task(id: timer) {
            if timer.preview {
                guard timer.timeout != .never else { return }
                do { try await Task.sleep(for: .seconds(timer.timeout.rawValue)) } catch { return }
                if state.playback?.action == "Wave" { state.cancel() }
            } else {
                await model.acknowledgeAfterTimeout(timer.alert, timeout: timer.timeout)
            }
        }
        .onChange(of: model.presentedAlert) { _, alert in state.reconcile(alert) }
        .onChange(of: model.attentionSequence) { _, _ in state.notify(model) }
        .onChange(of: model.previewState) { _, preview in
            state.cancel()
            if preview == .attention { state.notify(model) }
        }
    }
}
