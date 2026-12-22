import AppKit

struct NotchGeometry {
    let screenFrame: NSRect
    let originX: CGFloat
    let width: CGFloat
    let coverageHeight: CGFloat
    let hasPhysicalNotch: Bool

    var notch: NSRect {
        NSRect(x: originX, y: screenFrame.maxY - coverageHeight, width: width, height: coverageHeight)
    }

    var miniWidth: CGFloat { (coverageHeight * 160 / 170).rounded() }
    let miniGap: CGFloat = 5

    func miniFrame(scale: CGFloat) -> CGRect {
        // Snap from the top left: centering an even-sized sprite in an odd pixel count blurs it.
        let height = max(1, floor(coverageHeight * 0.88 * scale))
        let width = (height * 160 / 170).rounded()
        return CGRect(x: ((miniWidth * scale - width) / 2).rounded() / scale,
                      y: (coverageHeight * 0.02 * scale).rounded() / scale,
                      width: width / scale, height: height / scale)
    }

    func buttonFrame(pinned: Bool) -> NSRect {
        let extra = pinned ? miniWidth + miniGap : 0
        return NSRect(x: originX - extra, y: notch.minY, width: width + extra, height: coverageHeight)
    }

    var islandFrame: NSRect {
        let spread = min(160, max(38, (screenFrame.width - width) / 2))
        return NSRect(x: originX - spread, y: notch.minY - 42,
                      width: width + 2 * spread, height: coverageHeight + 42)
    }

    func cardFrame(height: CGFloat) -> NSRect {
        let w = min(426, screenFrame.width - 16)
        let x = min(max(screenFrame.minX + 8, notch.midX - w / 2), screenFrame.maxX - w - 8)
        return NSRect(x: x, y: notch.minY - 12 - height, width: w, height: height)
    }

    static func hasPhysicalNotch(screen: NSScreen) -> Bool {
        guard
            let leftArea = screen.auxiliaryTopLeftArea,
            let rightArea = screen.auxiliaryTopRightArea
        else {
            return false
        }
        return rightArea.minX > leftArea.maxX
    }

    static func syntheticCoverageHeight(
        screenFrame: NSRect,
        visibleFrame: NSRect,
        fallbackMenuBarHeight: CGFloat
    ) -> CGFloat {
        let reportedMenuBarHeight = max(0, screenFrame.maxY - visibleFrame.maxY)
        let menuBarHeight = reportedMenuBarHeight > 0 ? reportedMenuBarHeight : fallbackMenuBarHeight
        return min(max(0, menuBarHeight), screenFrame.height)
    }

}

extension NotchGeometry {
    init(screen: NSScreen) {
        screenFrame = screen.frame
        let scale = max(1, screen.backingScaleFactor)
        let pixel = 1 / scale

        if
            let leftArea = screen.auxiliaryTopLeftArea,
            let rightArea = screen.auxiliaryTopRightArea,
            rightArea.minX > leftArea.maxX
        {
            hasPhysicalNotch = true
            let minX = floor(leftArea.maxX * scale) / scale
            let maxX = ceil(rightArea.minX * scale) / scale
            let reportedHeight = max(
                screen.safeAreaInsets.top,
                leftArea.height,
                rightArea.height
            )
            let menuBarHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            let coverage = reportedHeight + max(0, menuBarHeight - reportedHeight) / 2

            originX = minX
            width = maxX - minX
            coverageHeight = ceil(coverage * scale) / scale + pixel
        } else {
            hasPhysicalNotch = false
            width = 160
            originX = screen.frame.midX - width / 2
            coverageHeight = Self.syntheticCoverageHeight(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                fallbackMenuBarHeight: NSStatusBar.system.thickness
            )
        }
    }
}
