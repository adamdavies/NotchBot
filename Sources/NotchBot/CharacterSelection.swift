import AppKit
import Combine
import NotchBotCore

enum PanelTheme: String, CaseIterable {
    case auto, light, dark

    var appearance: NSAppearance? {
        switch self {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum AlertTimeout: Int, CaseIterable {
    case ten = 10, twenty = 20, thirty = 30, never = 0
}

enum AuraIntensity: String, CaseIterable {
    case subtle, standard, strong

    var strength: Double {
        switch self {
        case .subtle: 0.55
        case .standard: 1
        case .strong: 1.76
        }
    }
}

@MainActor
final class AppearanceModel: ObservableObject {
    @Published var alwaysVisible: Bool {
        didSet { defaults.set(alwaysVisible, forKey: "alwaysVisible") }
    }

    @Published var alertTimeout: AlertTimeout {
        didSet { defaults.set(alertTimeout.rawValue, forKey: "alertTimeout") }
    }

    @Published var auraEnabled: Bool {
        didSet { defaults.set(auraEnabled, forKey: "auraEnabled") }
    }

    @Published var auraIntensity: AuraIntensity {
        didSet { defaults.set(auraIntensity.rawValue, forKey: "auraIntensity") }
    }

    @Published var theme: PanelTheme {
        didSet { defaults.set(theme.rawValue, forKey: "panelTheme") }
    }

    @Published var character: NotchCharacter {
        didSet {
            NotchCharacterPreference.save(character, to: defaults)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        alwaysVisible = defaults.bool(forKey: "alwaysVisible")
        alertTimeout = (defaults.object(forKey: "alertTimeout") as? Int).flatMap(AlertTimeout.init(rawValue:)) ?? .ten
        auraEnabled = defaults.object(forKey: "auraEnabled") as? Bool ?? true
        auraIntensity = defaults.string(forKey: "auraIntensity").flatMap(AuraIntensity.init) ?? .standard
        theme = defaults.string(forKey: "panelTheme").flatMap(PanelTheme.init) ?? .auto
        character = NotchCharacterPreference.load(from: defaults)
        NotchCharacterPreference.save(character, to: defaults)
    }
}
