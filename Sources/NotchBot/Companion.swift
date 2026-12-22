import NotchBotCore
import SwiftUI
import ImageIO

struct SpriteManifest: Decodable {
    struct Clip: Decodable {
        let width, height, frames: Int
        let loop: Bool
        let loopStart, loopEndExclusive, offsetY, edge: Int?
        let base: String?

        func index(tick: Int, exiting: Bool = false) -> Int {
            if let start = loopStart, let end = loopEndExclusive {
                if exiting { return min(frames - 1, end + tick) }
                if tick >= end { return start + (tick - start) % (end - start) }
            }
            return loop ? tick % frames : min(frames - 1, tick)
        }

        func rect(index: Int, columns: Int) -> CGRect {
            CGRect(x: index % columns * width, y: index / columns * height, width: width, height: height)
        }
    }

    struct Costume: Decodable {
        let pet: String
        let tier: Int
        let christmas: Bool
        let files: [String: String]
    }

    let columns, scale, pettingReleaseMs: Int
    let fps: Double
    let clips: [String: Clip]
    let costumes: [Costume]

    static let directory = Bundle.main.url(forResource: "Sprites", withExtension: nil)
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/Sprites")
    static let shared = try? JSONDecoder().decode(
        Self.self, from: Data(contentsOf: directory.appendingPathComponent("manifest.json"))
    )

    func file(_ character: NotchCharacter, tier: Int, christmas: Bool, clip: String) -> String? {
        let pet = character == .dog ? "Boxer" : character.displayName
        return costumes.first {
            $0.pet == pet && $0.tier == tier && $0.christmas == (christmas && tier >= 3)
        }?.files[clip]
    }
}

actor SpriteCache {
    static let shared = SpriteCache()
    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 6
    }

    func sheet(_ file: String) -> CGImage? {
        if let image = cache.object(forKey: file as NSString) { return image }
        let url = SpriteManifest.directory.appendingPathComponent(file)
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
        cache.setObject(image, forKey: file as NSString, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct Companion: View {
    let character: NotchCharacter
    let tier: Int
    let action: String
    let start: TimeInterval
    var petting = false
    var exiting = false
    @AppStorage("christmas") private var christmas = false
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sheet: CGImage?

    var body: some View {
        if let manifest = SpriteManifest.shared, let clip = manifest.clips[action],
           let file = manifest.file(character, tier: tier, christmas: christmas,
                                    clip: petting ? manifest.clips.first { $0.value.base == action }?.key ?? action : action) {
            // Cap at 60 Hz: crossfading a 20 fps clip gains nothing visible on 120 Hz displays.
            TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { _ in
                let elapsed = max(0, ProcessInfo.processInfo.systemUptime - start)
                let position = still ? (clip.edge == nil ? 0.0 : 15.0) : elapsed * manifest.fps
                let tick = Int(position)
                let fraction = position - Double(tick)
                Canvas { context, size in
                    guard let sheet else { return }
                    let scale = CGFloat(manifest.scale)
                    // Odd-height atlas rows alternate sampling phase on 1× displays.
                    let image = Image(decorative: sheet, scale: scale)
                        .interpolation(displayScale < scale ? .low : .none)
                    context.clip(to: Path(CGRect(origin: .zero, size: size)))
                    // Blend adjacent atlas cells at display cadence without changing clip duration.
                    context.blendMode = .plusLighter
                    for (time, weight) in [(tick, 1 - fraction), (tick + 1, fraction)] where weight > 0 {
                        let index = clip.index(tick: time, exiting: exiting)
                        let cell = clip.rect(index: index, columns: manifest.columns)
                        context.opacity = weight
                        context.draw(image, at: CGPoint(x: -cell.minX / scale, y: -cell.minY / scale), anchor: .topLeading)
                    }
                }
            }
            .frame(width: CGFloat(clip.width) / CGFloat(manifest.scale),
                   height: CGFloat(clip.height) / CGFloat(manifest.scale))
            .task(id: file) {
                let image = await SpriteCache.shared.sheet(file)
                if !Task.isCancelled { sheet = image }
            }
            .accessibilityHidden(true)
        }
    }
}

struct PetReaction {
    private(set) var deadline: TimeInterval = 0

    mutating func stroke(at time: TimeInterval) {
        deadline = time + Double(SpriteManifest.shared?.pettingReleaseMs ?? 1000) / 1000
    }

    func active(at time: TimeInterval) -> Bool { time < deadline }
}

struct PanelCompanion: View {
    @ObservedObject var model: ActivityModel
    let character: NotchCharacter
    @State private var start = ProcessInfo.processInfo.systemUptime
    @State private var levelStart: TimeInterval?
    @State private var reaction = PetReaction()
    @State private var petting = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var action: String {
        if levelStart != nil { return "Level up" }
        if model.previewSleeping { return "Sleeping" }
        let working = model.previewState.map { $0 == .working } ?? model.activeSessions.contains { $0.state == .working }
        return working ? "Working" : "Idle"
    }

    private func stroke() {
        reaction.stroke(at: ProcessInfo.processInfo.systemUptime)
        petting = true
    }

    var body: some View {
        Button(action: stroke) {
            Companion(character: character, tier: model.displayedCoolnessTier.rawValue,
                      action: action, start: levelStart ?? start, petting: petting)
                .frame(width: 56, height: 60, alignment: .bottom)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pet \(character.displayName)")
        .task(id: reaction.deadline) {
            guard petting else { return }
            let remaining = max(0, reaction.deadline - ProcessInfo.processInfo.systemUptime)
            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
            petting = reaction.active(at: ProcessInfo.processInfo.systemUptime)
        }
        .onChange(of: model.coolnessTier) { old, new in
            levelStart = new > old && !model.isPreviewing && !still ? ProcessInfo.processInfo.systemUptime : nil
        }
        .task(id: levelStart) {
            guard levelStart != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            levelStart = nil
        }
    }
}
