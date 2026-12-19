import Foundation
import Testing
@testable import NotchBotCore

@Test func characterPreferenceMigratesAndRoundTrips() throws {
    let suiteName = "NotchCharacterTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    #expect(NotchCharacterPreference.load(from: defaults) == .robot)
    for old in ["retro", "blob", "orb", "cat"] {
        defaults.set(old, forKey: NotchCharacterPreference.defaultsKey)
        #expect(NotchCharacterPreference.load(from: defaults) == (old == "cat" ? .cat : .robot))
    }
    for character in NotchCharacter.allCases {
        NotchCharacterPreference.save(character, to: defaults)
        #expect(NotchCharacterPreference.load(from: defaults) == character)
    }
}

@Test func invalidCharacterPreferenceFallsBackToRobot() throws {
    let suiteName = "NotchCharacterTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    defaults.set("file:///tmp/untrusted-character", forKey: NotchCharacterPreference.defaultsKey)
    #expect(NotchCharacterPreference.load(from: defaults) == .robot)
    #expect(NotchCharacter.allCases.map(\.displayName) == ["Robot", "Cat", "Dog"])
}
