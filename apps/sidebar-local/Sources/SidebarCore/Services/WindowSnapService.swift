import AppKit
import CoreGraphics
import Foundation

/// Computes window snap target frames (halves, quarters, thirds, maximize) and applies them via WindowService.
@MainActor
public final class WindowSnapService: ObservableObject {
    public static let shared = WindowSnapService()

    private var savedFrames: [CGWindowID: CGRect] = [:]

    public init() {}

    /// Pure geometry helper converting a Cocoa visible frame into a CG top-left snap frame.
    nonisolated public static func snapFrame(
        for zone: SnapZone,
        visibleCocoaFrame: CGRect,
        primaryScreenHeight: CGFloat,
        gap: CGFloat = 0
    ) -> CGRect {
        let vf = visibleCocoaFrame.insetBy(dx: gap, dy: gap)
        let cocoaTarget: CGRect
        switch zone {
        case .leftHalf:
            cocoaTarget = CGRect(x: vf.minX, y: vf.minY, width: vf.width / 2, height: vf.height)
        case .rightHalf:
            cocoaTarget = CGRect(x: vf.midX, y: vf.minY, width: vf.width / 2, height: vf.height)
        case .topHalf:
            cocoaTarget = CGRect(x: vf.minX, y: vf.midY, width: vf.width, height: vf.height / 2)
        case .bottomHalf:
            cocoaTarget = CGRect(x: vf.minX, y: vf.minY, width: vf.width, height: vf.height / 2)
        case .topLeftQuarter:
            cocoaTarget = CGRect(x: vf.minX, y: vf.midY, width: vf.width / 2, height: vf.height / 2)
        case .topRightQuarter:
            cocoaTarget = CGRect(x: vf.midX, y: vf.midY, width: vf.width / 2, height: vf.height / 2)
        case .bottomLeftQuarter:
            cocoaTarget = CGRect(x: vf.minX, y: vf.minY, width: vf.width / 2, height: vf.height / 2)
        case .bottomRightQuarter:
            cocoaTarget = CGRect(x: vf.midX, y: vf.minY, width: vf.width / 2, height: vf.height / 2)
        case .leftThird:
            cocoaTarget = CGRect(x: vf.minX, y: vf.minY, width: vf.width / 3, height: vf.height)
        case .centerThird:
            cocoaTarget = CGRect(x: vf.minX + vf.width / 3, y: vf.minY, width: vf.width / 3, height: vf.height)
        case .rightThird:
            cocoaTarget = CGRect(x: vf.minX + (vf.width * 2 / 3), y: vf.minY, width: vf.width / 3, height: vf.height)
        case .leftTwoThirds:
            cocoaTarget = CGRect(x: vf.minX, y: vf.minY, width: vf.width * 2 / 3, height: vf.height)
        case .rightTwoThirds:
            cocoaTarget = CGRect(x: vf.minX + vf.width / 3, y: vf.minY, width: vf.width * 2 / 3, height: vf.height)
        case .maximize:
            cocoaTarget = vf
        }

        return CGRect(
            x: cocoaTarget.minX,
            y: primaryScreenHeight - cocoaTarget.maxY,
            width: cocoaTarget.width,
            height: cocoaTarget.height
        )
    }

    public func snapZone(
        atScreenPoint point: CGPoint,
        screenFrame: CGRect,
        quadrantEnabled: Bool
    ) -> SnapZone? {
        let edgeThreshold: CGFloat = 18
        let cornerThreshold: CGFloat = 80
        let nearLeft = point.x <= screenFrame.minX + edgeThreshold
        let nearRight = point.x >= screenFrame.maxX - edgeThreshold
        let nearTop = point.y >= screenFrame.maxY - edgeThreshold
        let nearBottom = point.y <= screenFrame.minY + edgeThreshold

        if quadrantEnabled {
            if (nearLeft && point.y >= screenFrame.maxY - cornerThreshold) || (nearTop && point.x <= screenFrame.minX + cornerThreshold) {
                return .topLeftQuarter
            }
            if (nearRight && point.y >= screenFrame.maxY - cornerThreshold) || (nearTop && point.x >= screenFrame.maxX - cornerThreshold) {
                return .topRightQuarter
            }
            if (nearLeft && point.y <= screenFrame.minY + cornerThreshold) || (nearBottom && point.x <= screenFrame.minX + cornerThreshold) {
                return .bottomLeftQuarter
            }
            if (nearRight && point.y <= screenFrame.minY + cornerThreshold) || (nearBottom && point.x >= screenFrame.maxX - cornerThreshold) {
                return .bottomRightQuarter
            }
        }

        if nearLeft { return .leftHalf }
        if nearRight { return .rightHalf }
        if nearTop { return .maximize }
        if nearBottom { return .bottomHalf }
        return nil
    }

    public func snapFrontmostWindow(to zone: SnapZone, barReservedInsets: NSEdgeInsets = NSEdgeInsets()) {
        WindowService.shared.refreshWindows()
        guard let win = WindowService.shared.frontmostWindow() else { return }
        snapWindow(win, to: zone, barReservedInsets: barReservedInsets)
    }

    public func snapWindow(_ window: WindowInfo, to zone: SnapZone, barReservedInsets: NSEdgeInsets = NSEdgeInsets()) {
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 0
        let screen = screens.first(where: { $0.displayIDString == window.screenID }) ?? NSScreen.main ?? screens.first
        guard let screen else { return }

        if savedFrames[window.windowID] == nil {
            savedFrames[window.windowID] = window.bounds
        }

        var visible = screen.visibleFrame
        visible.origin.x += barReservedInsets.left
        visible.origin.y += barReservedInsets.bottom
        visible.size.width -= (barReservedInsets.left + barReservedInsets.right)
        visible.size.height -= (barReservedInsets.top + barReservedInsets.bottom)

        let targetCG = Self.snapFrame(for: zone, visibleCocoaFrame: visible, primaryScreenHeight: primaryHeight)
        WindowService.shared.setWindowFrame(window, cgFrame: targetCG)
        WindowService.shared.refreshWindows()
    }

    public func restoreFrontmostWindow() {
        WindowService.shared.refreshWindows()
        guard let win = WindowService.shared.frontmostWindow(),
              let saved = savedFrames.removeValue(forKey: win.windowID) else {
            return
        }
        WindowService.shared.setWindowFrame(win, cgFrame: saved)
        WindowService.shared.refreshWindows()
    }

    /// Computes a popover panel frame clamped strictly inside `visibleFrame` with `margin` clearance on every edge.
    nonisolated public static func clampedPopoverRect(
        position: ScreenPosition,
        barFrame: CGRect,
        visibleFrame: CGRect,
        preferredSize: CGSize,
        anchorPoint: CGPoint,
        margin: CGFloat = 10
    ) -> CGRect {
        let maxW = max(120, visibleFrame.width - margin * 2)
        let maxH = max(120, visibleFrame.height - margin * 2)
        let width = min(preferredSize.width, maxW)
        let height = min(preferredSize.height, maxH)

        var rawX: CGFloat
        var rawY: CGFloat
        switch position {
        case .bottom:
            rawX = anchorPoint.x - width / 2
            let aboveY = barFrame.maxY + 8
            if aboveY + height <= visibleFrame.maxY - margin {
                rawY = aboveY
            } else {
                let belowY = barFrame.minY - height - 8
                rawY = belowY >= visibleFrame.minY + margin ? belowY : visibleFrame.maxY - height - margin
            }
        case .left:
            rawX = barFrame.maxX + 8
            rawY = anchorPoint.y - height / 2
        case .right:
            rawX = barFrame.minX - width - 8
            rawY = anchorPoint.y - height / 2
        }

        let clampedX = max(visibleFrame.minX + margin, min(visibleFrame.maxX - width - margin, rawX))
        let clampedY = max(visibleFrame.minY + margin, min(visibleFrame.maxY - height - margin, rawY))
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: width.rounded(), height: height.rounded())
    }

    /// Computes the lowered/slid-off-screen frame for Dock-style auto-hide along the bar's screen edge.
    nonisolated public static func autoHiddenBarFrame(
        visibleBarFrame: CGRect,
        screenFrame: CGRect,
        position: ScreenPosition,
        peekVisiblePercentage: Double = 0
    ) -> CGRect {
        let peekFrac = max(0, min(0.4, peekVisiblePercentage / 100.0))
        switch position {
        case .bottom:
            let peekPx = (visibleBarFrame.height * peekFrac).rounded()
            return CGRect(
                x: visibleBarFrame.origin.x,
                y: screenFrame.minY - visibleBarFrame.height + peekPx,
                width: visibleBarFrame.width,
                height: visibleBarFrame.height
            )
        case .left:
            let peekPx = (visibleBarFrame.width * peekFrac).rounded()
            return CGRect(
                x: screenFrame.minX - visibleBarFrame.width + peekPx,
                y: visibleBarFrame.origin.y,
                width: visibleBarFrame.width,
                height: visibleBarFrame.height
            )
        case .right:
            let peekPx = (visibleBarFrame.width * peekFrac).rounded()
            return CGRect(
                x: screenFrame.maxX - peekPx,
                y: visibleBarFrame.origin.y,
                width: visibleBarFrame.width,
                height: visibleBarFrame.height
            )
        }
    }

    /// Computes the thin edge activation strip that raises an auto-hidden Sidebar on cursor touch.
    nonisolated public static func edgeTriggerRect(
        screenFrame: CGRect,
        visibleBarFrame: CGRect,
        position: ScreenPosition,
        limitToBar: Bool,
        thickness: CGFloat = 6
    ) -> CGRect {
        switch position {
        case .bottom:
            let x = limitToBar ? visibleBarFrame.minX : screenFrame.minX
            let w = limitToBar ? visibleBarFrame.width : screenFrame.width
            return CGRect(x: x, y: screenFrame.minY, width: w, height: thickness)
        case .left:
            let y = limitToBar ? visibleBarFrame.minY : screenFrame.minY
            let h = limitToBar ? visibleBarFrame.height : screenFrame.height
            return CGRect(x: screenFrame.minX, y: y, width: thickness, height: h)
        case .right:
            let y = limitToBar ? visibleBarFrame.minY : screenFrame.minY
            let h = limitToBar ? visibleBarFrame.height : screenFrame.height
            return CGRect(x: screenFrame.maxX - thickness, y: y, width: thickness, height: h)
        }
    }
}
