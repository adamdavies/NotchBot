import AppKit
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
    let success = try #require(manifest.clips["Mini Success"])
    #expect(success.edge == nil)
    #expect(success.frames == manifest.clips["Success"]?.frames)
    let missing = await SpriteCache.shared.sheet("missing.webp")
    #expect(missing == nil)
}

@Test @MainActor func miniatureLoopsMatchAtlasAcrossRowBoundaries() async throws {
    let manifest = try #require(SpriteManifest.shared)
    for (name, clip) in manifest.clips where name.hasPrefix("Mini ") && clip.loop {
        for character in NotchCharacter.allCases {
            let file = try #require(manifest.file(character, tier: 0, christmas: false, clip: name))
            let image = await SpriteCache.shared.sheet(file)
            let sheet = try #require(image)
            try checkLayerFrames(sheet, clip: clip, columns: manifest.columns, file: file)
        }
    }
}

@MainActor private func checkLayerFrames(_ sheet: CGImage, clip: SpriteManifest.Clip,
                                        columns: Int, file: String) throws {
    let layer = CALayer()
    layer.bounds = CGRect(x: 0, y: 0, width: clip.width, height: clip.height)
    layer.contents = sheet
    func bitmap() throws -> CGContext {
        try #require(CGContext(data: nil, width: clip.width, height: clip.height, bitsPerComponent: 8,
                               bytesPerRow: clip.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }
    let actual = try bitmap()
    let expected = try bitmap()
    for index in [0, columns - 1, columns, clip.frames - 1] {
        actual.clear(layer.bounds)
        expected.clear(layer.bounds)
        layer.contentsRect = clip.contentsRect(index: index, columns: columns, sheet: sheet)
        layer.render(in: actual)
        let cell = clip.rect(index: index, columns: columns)
        expected.draw(try #require(sheet.cropping(to: cell)), in: layer.bounds)
        let pixels = try #require(actual.data)
        let reference = try #require(expected.data)
        try #require(memcmp(pixels, reference, actual.bytesPerRow * actual.height) == 0, "\(file) frame \(index)")
    }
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
    #expect(manifest.clips["Success"]?.index(tick: 61) == 60)
    #expect(manifest.clips["Hold"]?.index(tick: 64) == 0)
    #expect(manifest.clips["Level up"]?.offsetY == -16)
}

@Test func attentionLoopsStayVisiblePastAllFiniteTimeouts() throws {
    let manifest = try #require(SpriteManifest.shared)
    let wave = try #require(manifest.clips["Wave"])
    let mini = try #require(manifest.clips["Mini Wave"])
    #expect(wave.index(tick: 0) == 0)
    #expect(wave.index(tick: 44) == 9)
    #expect(mini.loop && mini.fps == 60 && mini.frames == 192)
    for seconds in [10, 20, 30, 300] {
        let tick = Int(manifest.fps) * seconds
        #expect((9..<44).contains(wave.index(tick: tick)))
        #expect(wave.index(tick: tick) != wave.index(tick: tick + 1))
        #expect(mini.index(tick: seconds * 60) != mini.index(tick: seconds * 60 + 1))
    }
}

@Test func repeatedPettingExtendsTheReleaseWithoutRestartingPlayback() {
    var reaction = PetReaction()
    reaction.stroke(at: 0)
    reaction.stroke(at: 0.6)
    #expect(reaction.active(at: 1.2))
    #expect(!reaction.active(at: 1.6))
}
