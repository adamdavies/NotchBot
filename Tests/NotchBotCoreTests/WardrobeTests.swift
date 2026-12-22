import Foundation
import Testing
import NotchBotCore

@Test func fullCatalogueRemainsAffordableAfterTwoThousandTasks() {
    var profile = Progression()
    for _ in 0..<2000 { profile.complete() }
    for item in WardrobeItem.allCases {
        profile.choose(item, for: item.character ?? .robot)
        #expect(profile.owns(item))
    }
    #expect(profile.balance == 0 && profile.level == 201)
    for _ in 0..<10 { profile.complete() }
    #expect(profile.balance == 1)
}

@Test func permanentPurchasesAreSharedButOutfitsAreIndependent() throws {
    var profile = Progression()
    for _ in 0..<9 { profile.complete() }
    profile.choose(.beanie, for: .cat)
    #expect(!profile.owns(.beanie))
    profile.complete()
    #expect(profile.level == 2 && profile.balance == 1 && profile.progress == 0)
    profile.choose(.beanie, for: .cat)
    profile.choose(.beanie, for: .dog)
    profile.choose(.beanie, for: .cat, removing: true)
    #expect(profile.balance == 0)
    #expect(profile.outfit(for: .cat)[.hats] == nil)
    #expect(profile.outfit(for: .dog)[.hats] == .beanie)
    profile.choose(.santa, for: .cat)
    #expect(profile.outfit(for: .cat)[.hats] == .santa)
    for _ in 0..<250 { profile.complete() }
    profile.choose(.husky, for: .cat)
    #expect(profile.balance == 25)
    profile.choose(.husky, for: .dog)
    #expect(profile.balance == 0)
    let restored = try Progression.restore(JSONEncoder().encode(profile))
    #expect(restored == profile)
    #expect(restored.outfit(for: .dog)[.skins] == .husky)
}

@Test func backupRejectsInvalidPurchasesAndUnownedItems() throws {
    let original = try JSONEncoder().encode(Progression(upgrading: true))
    var object = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
    for purchases in [["crown": 12], ["beanie": -1], ["fake": 1], ["visor": Int.max]] {
        object["purchases"] = purchases
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: Error.self) { try Progression.restore(data) }
    }
    object["purchases"] = ["beanie": 3]
    let historical = try Progression.restore(JSONSerialization.data(withJSONObject: object))
    #expect(historical.balance == 7)
    object["outfits"] = ["cat": ["items": ["Hats": "crown"]]]
    let data = try JSONSerialization.data(withJSONObject: object)
    #expect(throws: Error.self) { try Progression.restore(data) }
}
