import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchPanelController {
    private let model: ActivityModel
    private let appearance: AppearanceModel
    private let displaySelection: DisplaySelectionModel
    private var displayPanels: [String: DisplayPanelController] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private var isShown = false

    init(
        model: ActivityModel,
        appearance: AppearanceModel,
        displaySelection: DisplaySelectionModel
    ) {
        self.model = model
        self.appearance = appearance
        self.displaySelection = displaySelection

        displaySelection.$selection
            .combineLatest(displaySelection.$screenRevision)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                self?.reconcilePanels()
            }
            .store(in: &cancellables)
    }

    func show() {
        isShown = true
        reconcilePanels()
    }

    func openPanel() {
        let target = displayPanels.values.first { $0.containsPointer } ?? displayPanels.values.first
        target?.open()
    }

    private func reconcilePanels() {
        guard isShown else { return }
        let targets = displaySelection.resolvedTargets()
        let targetIDs = Set(targets.map(\.id))

        let removedIDs = displayPanels.keys.filter { !targetIDs.contains($0) }
        for identifier in removedIDs {
            displayPanels.removeValue(forKey: identifier)?.close()
        }

        for target in targets {
            if let controller = displayPanels[target.id] {
                controller.position(on: target.screen)
            } else {
                let controller = DisplayPanelController(model: model, appearance: appearance)
                displayPanels[target.id] = controller
                controller.show(on: target.screen)
            }
        }
    }
}

@MainActor
private final class IslandHost: NSHostingView<NotchButton> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class ActivityWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    var dismiss: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

@MainActor
private final class DisplayPanelController {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let artwork = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let detail = ActivityWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
    private let navigation = PanelNavigationModel()
    private let island = IslandState()
    private let model: ActivityModel
    private let appearance: AppearanceModel
    private var geometry: NotchGeometry?
    private var dismissal: [Any] = []
    private var workspaceDismissal: [NSObjectProtocol] = []
    private var themeSubscription: AnyCancellable?

    var containsPointer: Bool { geometry?.screenFrame.contains(NSEvent.mouseLocation) == true }

    init(model: ActivityModel, appearance: AppearanceModel) {
        self.model = model
        self.appearance = appearance
        for window in [panel, artwork, detail] {
            window.hasShadow = false
            window.backgroundColor = .clear
            window.isOpaque = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.hidesOnDeactivate = false
            window.isMovable = false
            window.acceptsMouseMovedEvents = true
        }
        // The drawing window overlaps other apps' tabs. It must never receive a click.
        artwork.ignoresMouseEvents = true
        // Avoid scaling the panel's text during AppKit's window transition.
        detail.animationBehavior = .none
        // The card belongs to the Space it was opened on, so a Space swipe slides it away with that
        // Space instead of showing it on the incoming one until the Space-change notification lands.
        detail.collectionBehavior = [.fullScreenAuxiliary, .transient]
        themeSubscription = appearance.$theme.map(\.appearance).assign(to: \.appearance, on: detail)
        detail.dismiss = { [weak self] in self?.dismiss() }
        island.pointerOverNotch = { [weak panel] in
            panel?.frame.contains(NSEvent.mouseLocation) == true
        }
    }

    func show(on screen: NSScreen) {
        position(on: screen)
        artwork.orderFrontRegardless()
        panel.orderFrontRegardless()
    }

    func position(on screen: NSScreen) {
        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry
        let sprites = NSHostingView(rootView: NotchIsland(
            model: model, appearance: appearance, state: island, geometry: geometry
        ))
        sprites.sizingOptions = []
        artwork.contentView = sprites
        artwork.setFrame(geometry.islandFrame, display: true)
        let button = NotchButton(model: model, state: island, appearance: appearance,
                                 geometry: geometry, resize: { [weak panel] frame in
            panel?.setFrame(frame, display: true)
        }) { [weak self] in
            guard let self else { return }
            if island.expanded { dismiss() } else { open() }
        }
        let host = IslandHost(rootView: button)
        host.sizingOptions = []
        panel.setFrame(button.buttonFrame, display: false)
        panel.contentView = host
        if island.expanded { installCard() }
    }

    func open() {
        guard !island.expanded else { return }
        island.open(model: model)
        installCard()
        detail.makeKeyAndOrderFront(nil)
        dismissal = monitors([.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] in
            guard let self else { return }
            let point = NSEvent.mouseLocation
            if !detail.frame.contains(point), !panel.frame.contains(point) {
                dismiss()
            }
        }
        if let escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53, event.window === self?.detail else { return event }
            self?.dismiss()
            return nil
        }) { dismissal.append(escape) }
        observeMovingAway()
    }

    /// Closes the card on deliberate "move away" actions that produce no click: Command-Tab or
    /// any other activation of a different app, switching Spaces, display sleep and user switching.
    private func observeMovingAway() {
        let center = NSWorkspace.shared.notificationCenter
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let movedAway: [NSNotification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        workspaceDismissal = movedAway.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            }
        }
        workspaceDismissal.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ownPID else { return }
            MainActor.assumeIsolated { self?.dismiss() }
        })
    }

    private func installCard() {
        guard let geometry else { return }
        let maximum = min(560, geometry.screenFrame.height - geometry.coverageHeight - 32)
        let host = NSHostingView(rootView: ActivityPanel(
            model: model, appearance: appearance, navigation: navigation, maximumHeight: maximum
        ) { [weak self] height in
            guard let self, island.expanded else { return }
            detail.setFrame(geometry.cardFrame(height: height), display: true)
        })
        host.sizingOptions = []
        detail.setFrame(geometry.cardFrame(height: min(217, maximum)), display: false)
        detail.contentView = host
    }

    private func monitors(_ mask: NSEvent.EventTypeMask, action: @escaping () -> Void) -> [Any] {
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in action() }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            action()
            return event
        }
        return [global, local].compactMap { $0 }
    }

    private func dismiss() {
        dismissal.forEach(NSEvent.removeMonitor)
        dismissal.removeAll()
        workspaceDismissal.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceDismissal.removeAll()
        detail.orderOut(nil)
        detail.contentView = nil
        navigation.reset()
        island.close()
    }

    func close() {
        dismiss()
        island.cancel()
        artwork.orderOut(nil)
        artwork.contentView = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
