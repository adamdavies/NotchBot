import AppKit

@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        let icon = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 8.5, y: 0, width: 3, height: 3)).fill()
            NSRect(x: 9.5, y: 2, width: 1, height: 3).fill()
            let head = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 4, width: 17, height: 13),
                                    xRadius: 6.5, yRadius: 6.5)
            head.appendRoundedRect(NSRect(x: 3.5, y: 6, width: 13, height: 9), xRadius: 4.5, yRadius: 4.5)
            head.windingRule = .evenOdd
            head.fill()
            for x: CGFloat in [0, 18] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 8, width: 2, height: 5), xRadius: 1, yRadius: 1).fill()
            }
            for x: CGFloat in [6.5, 11.5] {
                NSBezierPath(roundedRect: NSRect(x: x, y: 8.5, width: 2, height: 4), xRadius: 1, yRadius: 1).fill()
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }()
}
