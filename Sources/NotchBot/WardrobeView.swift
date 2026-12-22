import SwiftUI
import NotchBotCore

struct WardrobeView: View {
    @ObservedObject var model: ActivityModel
    let character: NotchCharacter
    let back: () -> Void
    @State private var slot = WardrobeItem.Slot.hats
    @State private var selection: WardrobeItem?
    @State private var start = ProcessInfo.processInfo.systemUptime

    var body: some View {
        let profile = model.displayedProgression
        let outfit = profile.outfit(for: character)
        let selected = selection ?? outfit[slot]
        VStack(spacing: 12) {
            HStack {
                Button(action: back) {
                    Label("Wardrobe", systemImage: "chevron.left").font(.headline)
                }.buttonStyle(.plain).help("Back to activity")
                Spacer()
                if model.isPreviewing { Text("Preview").foregroundStyle(.secondary) }
                Label("\(profile.balance) \(profile.balance == 1 ? "token" : "tokens")", systemImage: "circle.hexagongrid.fill")
                    .font(.headline).foregroundStyle(.primary, .yellow)
            }
            ZStack {
                Companion(character: character, outfit: selected.map(outfit.trying) ?? outfit, action: "Idle", start: start)
                    .scaleEffect(1.5)
            }.frame(height: 92)
            Picker("Category", selection: $slot) {
                ForEach(WardrobeItem.Slot.allCases, id: \.self) { type in
                    Text(type == .skins && character != .robot ? "Breeds" : type.rawValue).tag(type)
                }
            }.labelsHidden().pickerStyle(.segmented)
                .onChange(of: slot) { selection = nil }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(WardrobeItem.allCases.filter {
                    $0.slot == slot && ($0.character ?? character) == character
                }, id: \.self) { item in
                    let equipped = outfit[slot] == item
                    let status = equipped ? "Equipped" : item.tokenCost == 0 ? "Free" :
                        profile.owns(item) ? "Owned" : "\(item.tokenCost) \(item.tokenCost == 1 ? "token" : "tokens")"
                    Button { selection = item } label: {
                        VStack(spacing: 3) {
                            Thumbnail(request: SpriteRequest(character: character, outfit: outfit.trying(item),
                                                             action: "Idle", thumbnail: true))
                            Text(item.name).font(.callout.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            HStack(spacing: 4) {
                                Circle().fill(item.rarity.color).frame(width: 7, height: 7)
                                Text(status).font(.caption)
                            }
                        }
                        .padding(.vertical, 7).frame(maxWidth: .infinity)
                        .background(.primary.opacity(selected == item ? 0.13 : 0.05), in: .rect(cornerRadius: 12))
                        .overlay {
                            if selected == item { RoundedRectangle(cornerRadius: 12).stroke(.mint, lineWidth: 2) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(item.rarity.name)
                    .accessibilityLabel("\(item.name), \(item.rarity.name), \(status)")
                    .accessibilityAddTraits(selected == item ? .isSelected : [])
                }
            }
            if let selected {
                purchase(selected, profile: profile, equipped: outfit[slot] == selected)
            } else {
                Text("Select an item to try it on").frame(height: 32)
            }
            Text(!model.isPreviewing
                 ? "Earn 1 token every 10 tasks. Purchases are permanent."
                 : "Debug preview · Purchases and outfits won’t be saved.")
                .font(.caption).foregroundStyle(Color.panelDetail)
        }.padding(.horizontal, 20).padding(.top, 18)
    }

    private func purchase(_ item: WardrobeItem, profile: Progression, equipped: Bool) -> some View {
        let owned = profile.owns(item)
        let missing = owned ? 0 : item.tokenCost - profile.balance
        let locked = equipped && item.slot == .skins
        let title: String
        if missing > 0 {
            let tasks = missing * 10 - profile.progress
            title = "\(tasks) more \(tasks == 1 ? "task" : "tasks") to unlock \(item.name)"
        } else if equipped {
            title = locked ? "\(item.name) equipped" : "Remove \(item.name)"
        } else if owned {
            title = "Equip \(item.name)"
        } else {
            title = "Buy & Equip \(item.name) · \(item.tokenCost) \(item.tokenCost == 1 ? "token" : "tokens")"
        }
        return Button {
            model.choose(item, for: character, removing: equipped)
            selection = nil
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(missing > 0 || locked)
    }
}

private struct Thumbnail: View {
    let request: SpriteRequest
    @State private var image: CGImage?

    var body: some View {
        Color.clear.frame(width: 44, height: 47).overlay {
            if let image { Image(decorative: image, scale: 2).resizable() }
        }.task(id: request) {
            let result = await SpriteCache.shared.sheet(request)
            if !Task.isCancelled { image = result }
        }
    }
}

private extension WardrobeItem {
    var rarity: (name: String, color: Color) {
        switch tokenCost {
        case 0: ("Free", .secondary)
        case 1...3: ("Common", .gray)
        case 4...6: ("Uncommon", .green)
        case 7...10: ("Rare", .blue)
        case 11...19: ("Epic", .purple)
        default: ("Legendary", .yellow)
        }
    }
}
