import AppKit
import NotchBotCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ActivityModel()
    let appearance = AppearanceModel()
    let displaySelection = DisplaySelectionModel()
    let integrations = IntegrationInstaller()
    private let eventServer = EventServer()
    private(set) var panelController: NotchPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.refreshNotificationStatus()
        panelController = NotchPanelController(
            model: model,
            appearance: appearance,
            displaySelection: displaySelection
        )
        panelController?.show()

        do {
            try eventServer.start { [weak self] data in
                guard let event = try? JSONDecoder().decode(AgentEvent.self, from: data) else { return }
                Task { @MainActor in
                    self?.model.receive(event)
                }
            }
        } catch {
            NSLog("NotchBot event server failed to start: \(error.localizedDescription)")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        eventServer.stop()
    }
}

@main
struct NotchBotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            NotchBotMenu(
                model: appDelegate.model,
                appearance: appDelegate.appearance,
                displaySelection: appDelegate.displaySelection,
                integrations: appDelegate.integrations,
                openPanel: { appDelegate.panelController?.openPanel() }
            )
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .renderingMode(.template)
                .accessibilityLabel("NotchBot")
        }
    }
}

private struct NotchBotMenu: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var appearance: AppearanceModel
    @ObservedObject var displaySelection: DisplaySelectionModel
    @ObservedObject var integrations: IntegrationInstaller
    let openPanel: () -> Void

    var body: some View {
        Text(statusText)
        Button("Show Activity", systemImage: "rectangle.stack", action: openPanel)
        Divider()
        Menu("Appearance", systemImage: "circle.lefthalf.filled") {
            Picker("Panel", selection: $appearance.theme) {
                ForEach(PanelTheme.allCases, id: \.self) { theme in
                    Text(theme.rawValue.capitalized).tag(theme)
                }
            }.pickerStyle(.inline)
            Divider()
            Picker("Character", selection: $appearance.character) {
                ForEach(NotchCharacter.allCases) { character in
                    Text(character.displayName).tag(character)
                }
            }.pickerStyle(.inline)
            Toggle("Always Visible", isOn: $appearance.alwaysVisible)
            Divider()
            Menu("Notch Aura", systemImage: "sun.max") {
                Toggle("Enabled", isOn: $appearance.auraEnabled)
                Divider()
                Picker("Intensity", selection: $appearance.auraIntensity) {
                    ForEach(AuraIntensity.allCases, id: \.self) { intensity in
                        Text(intensity.rawValue.capitalized).tag(intensity)
                    }
                }
                .pickerStyle(.inline)
                .disabled(!appearance.auraEnabled)
            }
            Menu("Alert Timeout", systemImage: "timer") {
                Picker("Alert Timeout", selection: $appearance.alertTimeout) {
                    ForEach(AlertTimeout.allCases, id: \.self) { timeout in
                        Text(timeout == .never ? "Never" : "\(timeout.rawValue) seconds").tag(timeout)
                    }
                }.pickerStyle(.inline).labelsHidden()
            }
        }
        Menu("Progress", systemImage: "bolt") {
            Button("Export Progress…") { transferProgress(importing: false) }
                .disabled(model.profileUnavailable)
            Button("Import Progress…") { transferProgress(importing: true) }
        }.disabled(model.isPreviewing)
        Menu("Display", systemImage: "display") {
            Picker("Display", selection: $displaySelection.selection) {
                Text("Automatic").tag(DisplaySelection.automatic)
                Text("All Displays").tag(DisplaySelection.all)
                ForEach(displaySelection.options) { display in
                    Text(display.name).tag(DisplaySelection.display(display.id))
                }
                if displaySelection.hasUnavailableSelection {
                    Text("Unavailable Display").tag(displaySelection.selection)
                }
            }.pickerStyle(.inline).labelsHidden()
        }
        Menu("Integrations", systemImage: "puzzlepiece.extension") {
            Text(integrations.message)
            if !integrations.requiresUpdate {
                Button(integrations.isInstalled ? "Reinstall Integrations" : "Install Integrations") {
                    integrations.install()
                }
            }
            Button("Remove Integrations", role: .destructive) { integrations.uninstall() }
        }
        if integrations.requiresUpdate {
            Button("Update Integrations", systemImage: "arrow.down.circle") { integrations.updateIntegrations() }
        }
        if #available(macOS 15, *) {
            settingsMenu.modifierKeyAlternate(.option) { debugMenu }
        } else {
            settingsMenu
            if NSEvent.modifierFlags.contains(.option) { debugMenu }
        }
        Divider()
        Button("Quit NotchBot") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var settingsMenu: some View {
        Menu("Settings", systemImage: "gearshape") {
            Toggle("Launch at Login", isOn: Binding(
                get: { integrations.launchesAtLogin },
                set: { _ in integrations.toggleLaunchAtLogin() }
            ))
            if ActivityModelNotificationDependencies.center != nil {
                notificationButton
            }
            Divider()
            Button(integrations.costTrackingEnabled ? "Disable Usage & Cost Tracking" : "Enable Usage & Cost Tracking") {
                if integrations.costTrackingEnabled {
                    integrations.disableCostTracking()
                } else {
                    confirmCostTracking()
                }
            }
            if integrations.costTrackingEnabled {
                Text(model.dailyCostMenuText)
                Button("Set Cost Alert…") { promptForCostAlert() }
            }
        }
    }

    private var debugMenu: some View {
        Menu("Debug", systemImage: "ladybug") {
            Menu("State Preview") {
                debugOption("Live", selected: model.previewState == nil) {
                    model.setPreviewState(nil)
                }
                debugOption("Sleeping", selected: model.previewSleeping) {
                    model.setPreviewState(.idle, sleeping: true)
                }
                debugOption("Idle", selected: model.previewState == .idle && !model.previewSleeping) {
                    model.setPreviewState(.idle)
                }
                debugOption("Working", selected: model.previewState == .working) {
                    model.setPreviewState(.working)
                }
                debugOption("Needs Input", selected: model.previewState == .attention) {
                    model.setPreviewState(.attention)
                }
            }
            Button("Preview Level Up & Wardrobe (+1 Token)") { model.previewLevelUp() }
            Button("Preview Full Budget (+200 Tokens)") { model.previewLevelUp(levels: 200) }
            debugOption("Sample History", selected: model.previewHistory != nil) {
                model.setSampleHistoryPreview(model.previewHistory == nil)
            }
            if model.isPreviewing {
                Divider()
                Button("Stop Debug Preview") { model.cancelPreview() }
            }
        }
    }

    private func transferProgress(importing: Bool) {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            do {
                if importing {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let data = try file.read(upToCount: Progression.maximumBytes + 1) ?? Data()
                    let profile = try Progression.restore(data)
                    let alert = NSAlert()
                    alert.messageText = "Replace your progress and wardrobe?"
                    alert.informativeText = "Restore Level \(profile.level) with \(profile.balance) tokens. This replaces all current purchases and outfits. Daily history is unaffected."
                    alert.addButton(withTitle: "Replace")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn { model.restoreProgress(profile) }
                } else {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = "NotchBot Progress.json"
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    try JSONEncoder().encode(model.progression).write(to: url, options: .atomic)
                }
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    private func confirmCostTracking() {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Enable usage and cost tracking?"
            alert.informativeText = "NotchBot will show estimated session costs and context-window usage.\n\nFor Claude Code, NotchBot wraps your status line command to read the session cost estimate and the context percentage Claude already reports. Your existing status line configuration (if any) will continue to work and will be restored when tracking is disabled.\n\nFor OpenCode, the NotchBot plugin reads session costs and calculates the same context percentage OpenCode shows in its own sidebar. Only the final percentage reaches NotchBot — token counts, context limits, and model details are not forwarded or stored.\n\nContext percentages are kept in memory only and are gone when NotchBot quits. Cost estimates are based on provider pricing and may not reflect enterprise discounts or subscription allowances."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Enable")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                integrations.enableCostTracking()
            }
        }
    }

    /// The menu-bar dropdown is a `.menu`-style `MenuBarExtra`, so it cannot host a text field.
    /// Threshold entry uses a modal alert, matching `confirmCostTracking()`.
    private func promptForCostAlert() {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Set daily cost alert"
            alert.informativeText = "NotchBot notifies you once a day when today's estimated agent spend passes this amount. Leave the field empty to turn the alert off.\n\nCost estimates are based on provider pricing and may not reflect enterprise discounts or subscription allowances."
            alert.alertStyle = .informational
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
            field.placeholderString = "Amount in USD, for example 10.00"
            if model.dailyCostAlertThreshold > 0 {
                field.stringValue = String(format: "%.2f", model.dailyCostAlertThreshold)
            }
            alert.accessoryView = field
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            model.setDailyCostThreshold(DailyCostAlert.parseThreshold(field.stringValue))
        }
    }

    private var statusText: String {
        if model.isPreviewing {
            let state = model.previewSleeping ? "Sleeping" : model.previewState.map(stateName) ?? "Live State"
            let tier = model.previewProgression.map { "Level \($0.level)" } ?? "Live Level"
            return "Debug: \(state) · \(tier)"
        }
        return switch model.robotState {
        case .idle: "No active agents"
        case .working: "An agent is working"
        case .attention: model.presentedAlert?.completion == true ? "An agent finished" : "An agent needs attention"
        }
    }

    private func stateName(_ state: RobotState) -> String {
        switch state {
        case .idle: "Idle"
        case .working: "Working"
        case .attention: "Needs Input"
        }
    }

    @ViewBuilder
    private func debugOption(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            if selected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    @ViewBuilder
    private var notificationButton: some View {
        switch model.notificationAuthorizationStatus {
        case .notDetermined:
            Button("Enable Notifications") { model.requestNotificationPermission() }
        case .denied:
            Button("Open Notification Settings") { model.openNotificationSettings() }
        case .authorized, .provisional, .ephemeral:
            Text("Notifications enabled")
                .font(.caption)
                .foregroundStyle(.secondary)
        @unknown default:
            EmptyView()
        }
    }
}
