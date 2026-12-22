import AppKit
import Testing
@testable import NotchBot

@Test func popoutsAreOutsideTheNotchTargetAndTheCardStaysAnchored() {
    let geometry = NotchGeometry(screenFrame: NSRect(x: -1920, y: 0, width: 1920, height: 1080),
                                 originX: -1040, width: 160, coverageHeight: 24, hasPhysicalNotch: false)
    let side = CGPoint(x: -860, y: 1068)
    let mini = CGPoint(x: geometry.notch.minX - 15, y: 1068)
    #expect(geometry.buttonFrame(pinned: false) == geometry.notch)
    let pinned = geometry.buttonFrame(pinned: true)
    #expect(pinned.contains(mini))
    #expect(pinned.maxX == geometry.notch.maxX)
    #expect(!pinned.contains(side))
    let bottom = CGPoint(x: -960, y: 1024)
    let glow = CGPoint(x: -930, y: 1024)
    let leftEdgeGlow = CGPoint(x: geometry.notch.minX - 100, y: 1079)
    let rightEdgeGlow = CGPoint(x: geometry.notch.maxX + 100, y: 1079)
    for point in [side, bottom, glow, leftEdgeGlow, rightEdgeGlow, CGPoint(x: -960, y: 1055)] {
        #expect(geometry.islandFrame.contains(point))
        #expect(!geometry.notch.contains(point))
    }
    for height: CGFloat in [190, 560] {
        #expect(geometry.cardFrame(height: height).maxY == geometry.notch.minY - 12)
        #expect(geometry.cardFrame(height: height).midX == geometry.notch.midX)
    }
}

@Test func miniatureUsesWholeBackingPixelsOnRetinaAndExternalDisplays() {
    for (height, scale) in [(34.5, 2.0), (24.0, 1.0), (25.0, 1.0), (32.0, 2.0)] {
        let geometry = NotchGeometry(screenFrame: .zero, originX: 0, width: 160,
                                     coverageHeight: height, hasPhysicalNotch: scale == 2)
        let frame = geometry.miniFrame(scale: scale)
        let pixels = frame.applying(CGAffineTransform(scaleX: scale, y: scale))
        #expect(pixels == pixels.integral)
        #expect(frame.maxX <= geometry.miniWidth && frame.maxY <= height)
        if height == 34.5 { #expect(pixels.size == CGSize(width: 56, height: 60)) }
    }
}

@Test func syntheticNotchUsesReportedMenuBarHeight() {
    let screen = NSRect(x: -1_920, y: 0, width: 1_920, height: 1_080)
    let visible = NSRect(x: -1_920, y: 0, width: 1_920, height: 1_055)

    let height = NotchGeometry.syntheticCoverageHeight(
        screenFrame: screen,
        visibleFrame: visible,
        fallbackMenuBarHeight: 24
    )

    #expect(height == 25)
}

@Test func syntheticNotchUsesFallbackForAutoHiddenMenuBar() {
    let screen = NSRect(x: 0, y: 0, width: 1_512, height: 982)

    let height = NotchGeometry.syntheticCoverageHeight(
        screenFrame: screen,
        visibleFrame: screen,
        fallbackMenuBarHeight: 24
    )

    #expect(height == 24)
}

@Test func syntheticNotchHeightCannotExceedDisplay() {
    let screen = NSRect(x: 0, y: 0, width: 100, height: 20)

    let height = NotchGeometry.syntheticCoverageHeight(
        screenFrame: screen,
        visibleFrame: screen,
        fallbackMenuBarHeight: 24
    )

    #expect(height == 20)
}
