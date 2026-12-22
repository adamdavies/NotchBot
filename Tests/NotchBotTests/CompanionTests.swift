import Foundation
import NotchBotCore
import Testing
@testable import NotchBot

@Test func bundledSpritesCoverEveryCostumeAndClip() async throws {
    let manifest = try #require(SpriteManifest.shared)
    #expect(manifest.scale == 2)
    #expect(manifest.fps == 20)
    var files = Set<String>()
    for character in NotchCharacter.allCases {
        for tier in 0...4 {
            for christmas in [false, true] {
                for (name, clip) in manifest.clips {
                    let file = try #require(manifest.file(character, tier: tier, christmas: christmas, clip: name))
                    #expect(file.contains("-christmas") == (christmas && tier >= 3))
                    guard files.insert(file).inserted else { continue }
                    let sheet = await SpriteCache.shared.sheet(file)
                    let image = try #require(sheet, "\(file)")
                    let last = clip.rect(index: clip.frames - 1, columns: manifest.columns)
                    #expect(image.width == clip.width * manifest.columns)
                    #expect(image.height == Int(last.maxY))
                    if let base = clip.base {
                        #expect(manifest.clips[base]?.frames == clip.frames)
                        #expect(manifest.clips[base]?.offsetY == clip.offsetY)
                    }
                }
            }
        }
    }
    #expect(files.count == 357)
    for action in ["Idle", "Working", "Sleeping"] {
        let panel = try #require(manifest.clips[action])
        let mini = try #require(manifest.clips["Mini \(action)"])
        let fps = try #require(mini.fps)
        #expect(fps == 60)
        #expect(mini.loop && mini.width < panel.width && mini.height < panel.height)
        #expect(Double(mini.frames) / fps == Double(panel.frames) / manifest.fps)
    }
    for action in ["Wave", "Success"] {
        let mini = try #require(manifest.clips["Mini \(action)"])
        #expect(mini.edge == nil)
        #expect(mini.frames == manifest.clips[action]?.frames)
    }
    let missing = await SpriteCache.shared.sheet("missing.webp")
    #expect(missing == nil)
}

@Test @MainActor func alwaysVisibleIsOptInAndPersists() throws {
    let suite = "Mini-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppearanceModel(defaults: defaults)
    #expect(!model.alwaysVisible)
    model.alwaysVisible = true
    #expect(AppearanceModel(defaults: defaults).alwaysVisible)
}

@Test func spriteCropsAndPlaybackRespectAtlasBoundaries() throws {
    let manifest = try #require(SpriteManifest.shared)
    let hover = try #require(manifest.clips["Hover"])
    #expect(hover.rect(index: 8, columns: manifest.columns) == CGRect(x: 0, y: 104, width: 104, height: 104))
    #expect(hover.index(tick: 0) == 0)
    #expect(hover.index(tick: 73) == 73)
    #expect(hover.index(tick: 74) == 10)
    #expect(hover.index(tick: 0, exiting: true) == 74)
    #expect(hover.index(tick: 7, exiting: true) == 80)
    #expect(manifest.clips["Wave"]?.index(tick: 61) == 60)
    #expect(manifest.clips["Hold"]?.index(tick: 64) == 0)
    #expect(manifest.clips["Level up"]?.offsetY == -16)
}

@Test func repeatedPettingExtendsTheReleaseWithoutRestartingPlayback() {
    var reaction = PetReaction()
    reaction.stroke(at: 0)
    reaction.stroke(at: 0.6)
    #expect(reaction.active(at: 1.2))
    #expect(!reaction.active(at: 1.6))
}
