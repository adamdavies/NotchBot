import Foundation

public enum NotchCharacter: String, CaseIterable, Identifiable, Sendable {
    case robot
    case cat
    case dog

    public var id: String { rawValue }

    public var displayName: String { rawValue.capitalized }
}

public enum NotchCharacterPreference {
    public static let defaultsKey = "selectedCharacter"

    public static func load(from defaults: UserDefaults) -> NotchCharacter {
        defaults.string(forKey: defaultsKey)
            .flatMap(NotchCharacter.init(rawValue:)) ?? .robot
    }

    public static func save(_ character: NotchCharacter, to defaults: UserDefaults) {
        defaults.set(character.rawValue, forKey: defaultsKey)
    }
}
