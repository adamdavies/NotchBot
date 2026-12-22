import Foundation

public enum WardrobeItem: String, CaseIterable, Codable, Sendable {
    case beanie, sprout, topHat, crown, starlight, santa
    case readers, shades, hearts, aviators, pixel, visor
    case ice, rose, mint, amber, violet, ruby
    case pearl, lilac, cocoa
    case bombay, tabby, siamese
    case boxer, dalmatian, husky

    public enum Slot: String, CaseIterable, Sendable {
        case hats = "Hats", glasses = "Glasses", glows = "Glows", skins = "Skins"
    }

    public var character: NotchCharacter? {
        switch self {
        case .pearl, .lilac, .cocoa: .robot
        case .bombay, .tabby, .siamese: .cat
        case .boxer, .dalmatian, .husky: .dog
        default: nil
        }
    }

    public var slot: Slot {
        switch self {
        case .beanie, .sprout, .topHat, .crown, .starlight, .santa: .hats
        case .readers, .shades, .hearts, .aviators, .pixel, .visor: .glasses
        case .ice, .rose, .mint, .amber, .violet, .ruby: .glows
        default: .skins
        }
    }

    public var name: String {
        switch self {
        case .tabby: "American Shorthair"
        case .topHat: "Top Hat"
        default: rawValue.capitalized
        }
    }

    public var tokenCost: Int {
        switch self {
        case .santa, .pearl, .bombay, .boxer: 0
        case .beanie, .readers, .ice: 1
        case .shades, .rose: 2
        case .sprout, .mint: 3
        case .hearts, .amber: 4
        case .topHat, .aviators, .violet: 6
        case .pixel, .lilac, .cocoa: 8
        case .ruby: 10
        case .crown: 12
        case .visor, .tabby, .dalmatian: 15
        case .starlight: 20
        case .siamese, .husky: 25
        }
    }
}

public struct Outfit: Codable, Hashable, Sendable {
    private var items: [String: WardrobeItem] = [:]

    public init() {}

    public subscript(slot: WardrobeItem.Slot) -> WardrobeItem? { items[slot.rawValue] }

    public func trying(_ item: WardrobeItem) -> Self {
        var result = self
        result.items[item.slot.rawValue] = item
        return result
    }

    fileprivate mutating func remove(_ item: WardrobeItem) {
        items[item.slot.rawValue] = nil
    }

    fileprivate func valid(for character: NotchCharacter, profile: Progression) -> Bool {
        items.allSatisfy { slot, item in
            item.slot.rawValue == slot && (item.character ?? character) == character && profile.owns(item)
        }
    }
}

public struct Progression: Codable, Equatable, Sendable {
    public static let key = "wardrobeProfile"
    private var version = 1
    public private(set) var completions = 0
    private var bonus = 0
    private var purchases: [String: Int] = [:]
    private var outfits: [String: Outfit] = [:]
    public var level: Int { 1 + completions / 10 }
    public var progress: Int { completions % 10 }
    public var balance: Int { bonus + completions / 10 - purchases.values.reduce(0, +) }

    public init(upgrading: Bool = false) {
        bonus = upgrading ? 10 : 0
    }

    public mutating func complete() {
        if completions < Int.max { completions += 1 }
    }

    public func owns(_ item: WardrobeItem) -> Bool {
        item.tokenCost == 0 || purchases[item.rawValue] != nil
    }

    public func outfit(for character: NotchCharacter) -> Outfit {
        let current = outfits[character.rawValue] ?? Outfit()
        guard current[.skins] == nil else { return current }
        return current.trying(character == .robot ? .pearl : character == .cat ? .bombay : .boxer)
    }

    public mutating func choose(_ item: WardrobeItem, for character: NotchCharacter, removing: Bool = false) {
        guard (item.character ?? character) == character else { return }
        var outfit = outfit(for: character)
        if removing {
            guard item.slot != .skins, outfit[item.slot] == item else { return }
            outfit.remove(item)
        } else {
            if !owns(item) {
                guard balance >= item.tokenCost else { return }
                purchases[item.rawValue] = item.tokenCost
            }
            outfit = outfit.trying(item)
        }
        outfits[character.rawValue] = outfit
    }

    public static let maximumBytes = 16_384

    public static func restore(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.version == 1, value.completions >= 0, [0, 10].contains(value.bonus),
              value.purchases.allSatisfy({ id, price in
                  guard let item = WardrobeItem(rawValue: id) else { return false }
                  return item.tokenCost > 0 && (1...10000).contains(price)
              }), value.balance >= 0,
              value.outfits.allSatisfy({ id, outfit in
                  guard let character = NotchCharacter(rawValue: id) else { return false }
                  return outfit.valid(for: character, profile: value)
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
}
