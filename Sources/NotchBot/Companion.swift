import NotchBotCore
import SwiftUI
import ImageIO

struct SpriteManifest: Decodable {
    struct Clip: Decodable {
        let width, height, frames: Int
        let fps: Double?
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

        func contentsRect(index: Int, columns: Int, sheet: CGImage) -> CGRect {
            var cell = rect(index: index, columns: columns)
            // The atlas counts rows from the top; the unflipped macOS layer starts at the bottom.
            cell.origin.y = CGFloat(sheet.height) - cell.maxY
            return cell.applying(CGAffineTransform(scaleX: 1 / CGFloat(sheet.width), y: 1 / CGFloat(sheet.height)))
        }
    }

    let columns, scale, pettingReleaseMs: Int
    let fps: Double
    let clips: [String: Clip]
    let layers: [String: [String: String]]

    static let directory = Bundle.main.url(forResource: "Sprites", withExtension: nil)
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources/Sprites")
    static let shared = try? JSONDecoder().decode(
        Self.self, from: Data(contentsOf: directory.appendingPathComponent("manifest.json"))
    )

}

struct SpriteRequest: Hashable {
    let character: NotchCharacter
    let outfit: Outfit
    let action: String
    var thumbnail = false

    var key: String {
        let items = WardrobeItem.Slot.allCases.compactMap { outfit[$0]?.rawValue }
        return ([character.rawValue, action, thumbnail ? "still" : "loop"] + items).joined(separator: "/")
    }
}

actor SpriteCache {
    static let shared = SpriteCache()
    private let cache = NSCache<NSString, CGImage>()

    init() {
        cache.totalCostLimit = 24 * 1024 * 1024
        cache.countLimit = 32
    }

    private func layer(_ file: String) -> CGImage? {
        if let image = cache.object(forKey: file as NSString) { return image }
        let url = SpriteManifest.directory.appendingPathComponent(file)
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
        cache.setObject(image, forKey: file as NSString, cost: image.bytesPerRow * image.height)
        return image
    }

    func sheet(_ request: SpriteRequest) -> CGImage? {
        let key = request.key as NSString
        if let image = cache.object(forKey: key) { return image }
        let pet = request.character == .dog ? "Boxer" : request.character.displayName
        let outfit = request.outfit
        guard let manifest = SpriteManifest.shared, let clip = manifest.clips[request.action],
              let files = manifest.layers["\(pet)/\(request.action)"],
              let skin = outfit[.skins]?.rawValue else { return nil }
        let width = clip.width * manifest.columns
        let height = clip.height * ((clip.frames + manifest.columns - 1) / manifest.columns)
        guard let context = CGContext(data: nil, width: request.thumbnail ? clip.width : width,
                                      height: request.thumbnail ? clip.height : height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: context.height - height, width: width, height: height)
        let glow = outfit[.glows]?.glowColor
        var parts = [String]()
        if glow != nil { parts.append("ground/") }
        parts.append("body/\(skin)")
        if glow != nil { parts += ["collar/", "tag/"] }
        parts.append("head/\(skin)")
        if let glasses = outfit[.glasses] { parts.append("glasses/\(glasses.rawValue)") }
        if let hat = outfit[.hats] { parts.append("hat/\(hat.rawValue.lowercased())") }
        parts.append("front/\(skin)")
        for part in parts {
            guard let file = files[part] else { continue }
            guard !Task.isCancelled, let layer = layer(file) else { return nil }
            if let glow, part == "ground/" || part == "collar/" {
                context.saveGState()
                context.clip(to: rect, mask: layer)
                context.setFillColor(glow)
                context.fill(rect)
                context.restoreGState()
            } else {
                context.draw(layer, in: rect)
            }
        }
        guard let image = context.makeImage() else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

private extension WardrobeItem {
    var glowColor: CGColor {
        let rgb: Int = switch self {
        case .mint: 0x00ff9d
        case .rose: 0xff308c
        case .amber: 0xffac00
        case .violet: 0x9345ff
        case .ruby: 0xff2035
        default: 0x00e5ff
        }
        return CGColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

// Let the render server play persistent loops without waking SwiftUI every frame.
private struct MiniLoop: NSViewRepresentable {
    let sheet: CGImage
    let clip: SpriteManifest.Clip
    let manifest: SpriteManifest

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = CALayer()
        view.layer = layer
        view.wantsLayer = true
        layer.minificationFilter = .linear
        let frames = (0..<clip.frames).map { index in
            NSValue(rect: clip.contentsRect(index: index, columns: manifest.columns, sheet: sheet))
        }
        layer.contentsRect = frames[0].rectValue
        let animation = CAKeyframeAnimation(keyPath: "contentsRect")
        animation.values = frames
        animation.calculationMode = .discrete
        animation.duration = Double(clip.frames) / (clip.fps ?? manifest.fps)
        animation.repeatCount = .infinity
        layer.add(animation, forKey: "sprite")
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.layer?.contents = sheet
    }
}

struct Companion: View {
    let character: NotchCharacter
    let outfit: Outfit
    let action: String
    let start: TimeInterval
    var petting = false
    var exiting = false
    var miniSize: CGSize?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sheet: CGImage?

    var body: some View {
        if let manifest = SpriteManifest.shared, let clip = manifest.clips[action] {
            let request = SpriteRequest(character: character, outfit: outfit,
                action: petting ? manifest.clips.first { $0.value.base == action }?.key ?? action : action)
            let scale = miniSize.map { CGFloat(clip.height) / $0.height } ?? CGFloat(manifest.scale)
            Group {
                if miniSize != nil, clip.loop, !still {
                    if let sheet {
                        MiniLoop(sheet: sheet, clip: clip, manifest: manifest)
                            .allowsHitTesting(false)
                    } else {
                        Color.clear
                    }
                } else {
                    canvas(clip: clip, manifest: manifest, scale: scale)
                }
            }
            .frame(width: miniSize?.width ?? CGFloat(clip.width) / scale, height: CGFloat(clip.height) / scale)
            .task(id: request) {
                if sheet?.width != clip.width * manifest.columns ||
                   sheet?.height != clip.height * ((clip.frames + manifest.columns - 1) / manifest.columns) {
                    sheet = nil
                }
                let image = await SpriteCache.shared.sheet(request)
                if !Task.isCancelled { sheet = image }
            }
            .accessibilityHidden(true)
        }
    }

    private func canvas(clip: SpriteManifest.Clip, manifest: SpriteManifest, scale: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { _ in
            let elapsed = max(0, ProcessInfo.processInfo.systemUptime - start)
            let position = still ? (clip.edge == nil ? 0.0 : 15.0) : elapsed * (clip.fps ?? manifest.fps)
            let tick = Int(position)
            let fraction = position - Double(tick)
            Canvas { [sheet] context, size in
                guard let sheet else { return }
                // Odd-height atlas rows alternate sampling phase on 1× displays.
                let image = Image(decorative: sheet, scale: scale)
                    .interpolation(displayScale < scale ? .low : .none)
                context.clip(to: Path(CGRect(origin: .zero, size: size)))
                if miniSize != nil {
                    context.scaleBy(x: size.width * scale / CGFloat(clip.width), y: 1)
                }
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
    }
}

struct PetReaction {
    private(set) var deadline: TimeInterval = 0

    mutating func stroke(at time: TimeInterval) {
        deadline = time + Double(SpriteManifest.shared?.pettingReleaseMs ?? 1000) / 1000
    }

    func active(at time: TimeInterval) -> Bool { time < deadline }
}

extension ActivityModel {
    var companionAction: String {
        if previewSleeping { return "Sleeping" }
        let working = previewState.map { $0 == .working } ?? activeSessions.contains { $0.state == .working }
        return working ? "Working" : "Idle"
    }
}

struct MiniCompanion: View {
    @ObservedObject var model: ActivityModel
    let character: NotchCharacter
    let playback: IslandState.Playback?
    let geometry: NotchGeometry
    @Environment(\.displayScale) private var displayScale
    @State private var start = ProcessInfo.processInfo.systemUptime

    var body: some View {
        let alert = playback.flatMap { $0.side ? $0 : nil }
        let action = "Mini \(alert?.action ?? model.companionAction)"
        let frame = geometry.miniFrame(scale: displayScale)
        Companion(character: character, outfit: model.displayedProgression.outfit(for: character),
                  action: action, start: alert?.start ?? start, miniSize: frame.size)
            .id(action)
            .offset(x: frame.minX, y: frame.minY)
            .frame(width: geometry.miniWidth, height: geometry.coverageHeight, alignment: .topLeading)
    }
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
        return model.companionAction
    }

    private func stroke() {
        reaction.stroke(at: ProcessInfo.processInfo.systemUptime)
        petting = true
    }

    var body: some View {
        Button(action: stroke) {
            Companion(character: character, outfit: model.displayedProgression.outfit(for: character),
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
        .onChange(of: model.rewardLevel) { _, level in
            levelStart = level != nil && model.presentedAlert?.completion != false && !still
                ? ProcessInfo.processInfo.systemUptime : nil
        }
        .task(id: levelStart) {
            guard levelStart != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            levelStart = nil
        }
    }
}
