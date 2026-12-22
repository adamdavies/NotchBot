import AppKit
import NotchBotCore
import Testing
@testable import NotchBot

@Test @MainActor func disablingAuraPreservesChosenIntensityAcrossLaunches() throws {
    let suite = "Aura-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppearanceModel(defaults: defaults)
    #expect(model.auraEnabled)
    #expect(model.auraIntensity == .standard)
    model.auraIntensity = .strong
    model.auraEnabled = false
    let restored = AppearanceModel(defaults: defaults)
    #expect(!restored.auraEnabled)
    restored.auraEnabled = true
    #expect(restored.auraIntensity == .strong)
}

@Test @MainActor func panelThemeFollowsSystemUntilOverriddenAndSurvivesRelaunch() throws {
    let suite = "PanelTheme-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppearanceModel(defaults: defaults)
    #expect(model.theme == .auto)
    for theme in [PanelTheme.dark, .light, .auto] {
        model.theme = theme
        let restored = AppearanceModel(defaults: defaults)
        #expect(restored.theme == theme)
        let name = restored.theme.appearance?.name
        switch theme {
        case .auto: #expect(name == nil)
        case .dark: #expect(name == .darkAqua)
        case .light: #expect(name == .aqua)
        }
    }
}

@Test @MainActor func stateAndWardrobePreviewsAreIndependentUntilStopped() throws {
    let suiteName = "DebugPreviewTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let model = ActivityModel(defaults: defaults)
    defer { model.shutdown() }

    model.setPreviewState(.working)
    #expect(model.progression.balance == 0)
    let saved = defaults.data(forKey: Progression.key)
    model.previewLevelUp()
    model.choose(.beanie, for: .cat, removing: false)
    #expect(model.displayedRobotState == .working)
    #expect(model.displayedProgression.outfit(for: .cat)[.hats] == .beanie)
    #expect(model.isPreviewing)

    model.setPreviewState(nil)
    #expect(model.displayedRobotState == model.robotState)
    #expect(model.displayedProgression.level == 2)
    #expect(model.isPreviewing)

    model.cancelPreview()
    #expect(model.previewState == nil)
    #expect(model.previewProgression == nil)
    #expect(!model.progression.owns(.beanie))
    #expect(defaults.data(forKey: Progression.key) == saved)
    #expect(!model.isPreviewing)
}

@Test @MainActor func unknownProfileIsNotOverwritten() throws {
    let suiteName = "WardrobeTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let unsupported = Data(#"{"version":2}"#.utf8)
    defaults.set(unsupported, forKey: Progression.key)
    let model = ActivityModel(defaults: defaults)
    defer { model.shutdown() }
    #expect(model.profileUnavailable)
    model.choose(.santa, for: .dog, removing: false)
    #expect(defaults.data(forKey: Progression.key) == unsupported)
    model.restoreProgress(Progression())
    #expect(!model.profileUnavailable)
}
