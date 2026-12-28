import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public struct WindowInfo: Identifiable, Equatable, Sendable {
    public var id: CGWindowID { windowID }
    public let windowID: CGWindowID
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let ownerName: String
    public let title: String
    public let bounds: CGRect
    public let screenID: String?
    public let isMinimized: Bool
    public let isFullscreen: Bool
    public let isOnScreen: Bool
    public let spaceID: Int?
    public let spaceOrdinal: Int?
}

/// Enumerates, focuses, resizes, and arranges application windows via CGWindowList + AXUIElement.
@MainActor
public final class WindowService: ObservableObject {
    public static let shared = WindowService()

    @Published public private(set) var windows: [WindowInfo] = []
    private var pollTimer: Timer?

    private init() {
        refreshWindows()
    }

    public func startMonitoring(interval: TimeInterval = 1.0) {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshWindows()
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    public func refreshWindows() {
        let options: CGWindowListOption = [.excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return
        }

        let runningByPID = Dictionary(
            NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 0
        let scTitles = ScreenCaptureService.shared.liveWindowTitles
        let axTrusted = AXIsProcessTrusted()
        var axCache: [pid_t: [AXWindowSnapshot]] = [:]

        var collected: [WindowInfo] = []
        for entry in rawList {
            guard let layer = entry[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let wid = entry[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  cgRect.width >= 50 && cgRect.height >= 50 else {
                continue
            }

            if let app = runningByPID[pid], app.activationPolicy != .regular {
                continue
            }
            if pid == ProcessInfo.processInfo.processIdentifier {
                continue
            }

            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            let isOnScreen = (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? "App"
            let cgTitle = ((entry[kCGWindowName as String] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedTitle = cgTitle
            if resolvedTitle.isEmpty, let scTitle = scTitles[wid], !scTitle.isEmpty {
                resolvedTitle = scTitle
            }

            var matchedAX: AXWindowSnapshot?
            var axListForPID: [AXWindowSnapshot] = []
            if axTrusted {
                if axCache[pid] == nil {
                    axCache[pid] = Self.readAXWindowSnapshots(for: pid)
                }
                axListForPID = axCache[pid] ?? []
                matchedAX = axListForPID.first(where: {
                    abs($0.bounds.origin.x - cgRect.origin.x) < 10 && abs($0.bounds.origin.y - cgRect.origin.y) < 10
                }) ?? axListForPID.first(where: {
                    abs($0.bounds.width - cgRect.width) < 12 && abs($0.bounds.height - cgRect.height) < 12 && (!$0.title.isEmpty || !$0.isMinimized)
                })
                if resolvedTitle.isEmpty, let axTitle = matchedAX?.title, !axTitle.isEmpty {
                    resolvedTitle = axTitle
                }
            }

            if !Self.shouldIncludeRawWindow(
                isOnScreen: isOnScreen,
                alpha: alpha,
                bounds: cgRect,
                resolvedTitle: resolvedTitle,
                hasAXMatch: matchedAX != nil,
                axListWasAvailable: !axListForPID.isEmpty,
                matchedAXSubrole: matchedAX?.subrole
            ) {
                continue
            }

            // Convert CG top-left coordinates to Cocoa bottom-left coordinates for screen matching
            let cocoaY = primaryHeight - cgRect.origin.y - cgRect.height
            let cocoaRect = CGRect(x: cgRect.origin.x, y: cocoaY, width: cgRect.width, height: cgRect.height)
            let screen = screens.max(by: {
                $0.frame.intersection(cocoaRect).area < $1.frame.intersection(cocoaRect).area
            })
            let screenID = screen?.displayIDString
            let isFullscreen = screen.map { abs(cocoaRect.width - $0.frame.width) < 2 && abs(cocoaRect.height - $0.frame.height) < 2 } ?? false
            let space = SpaceOrderService.shared.spaceInfo(for: wid)
            let resolvedMinimized: Bool
            if let matchedAX {
                resolvedMinimized = matchedAX.isMinimized
            } else {
                resolvedMinimized = !isOnScreen && !isFullscreen && !resolvedTitle.isEmpty && space == nil
            }

            collected.append(WindowInfo(
                windowID: wid,
                pid: pid,
                bundleIdentifier: runningByPID[pid]?.bundleIdentifier,
                ownerName: ownerName,
                title: resolvedTitle.isEmpty ? ownerName : resolvedTitle,
                bounds: cgRect,
                screenID: screenID,
                isMinimized: resolvedMinimized,
                isFullscreen: isFullscreen,
                isOnScreen: isOnScreen,
                spaceID: space?.spaceID,
                spaceOrdinal: space?.ordinal
            ))
        }

        windows = collected
    }

    private struct AXWindowSnapshot {
        let title: String
        let bounds: CGRect
        let isMinimized: Bool
        let subrole: String?
    }

    /// Filters out invisible/phantom off-screen backing windows so apps do not show duplicate "Minimized" ghosts.
    nonisolated public static func shouldIncludeRawWindow(
        isOnScreen: Bool,
        alpha: Double,
        bounds: CGRect,
        resolvedTitle: String,
        hasAXMatch: Bool,
        axListWasAvailable: Bool,
        matchedAXSubrole: String? = nil
    ) -> Bool {
        guard alpha > 0.01 else { return false }
        if !isOnScreen {
            if bounds.width < 120 || bounds.height < 120 { return false }
            if axListWasAvailable && !hasAXMatch { return false }
            if !axListWasAvailable && resolvedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return false
            }
            if let subrole = matchedAXSubrole,
               subrole != (kAXStandardWindowSubrole as String),
               subrole != (kAXDialogSubrole as String) {
                return false
            }
        }
        return true
    }

    /// Computes proportional card dimensions preserving the window's true aspect ratio.
    nonisolated public static func previewCardSize(for windowBounds: CGRect, targetHeight: CGFloat) -> CGSize {
        let h = max(84, min(260, targetHeight))
        let aspect = windowBounds.height > 1 ? (windowBounds.width / windowBounds.height) : 1.5
        let clampedAspect = max(0.65, min(2.4, aspect))
        return CGSize(width: (h * clampedAspect).rounded(), height: h)
    }

    private static func readAXWindowSnapshots(for pid: pid_t) -> [AXWindowSnapshot] {
        let appEl = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return []
        }
        return axWindows.map { axWin in
            var titleRef: CFTypeRef?
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            var minRef: CFTypeRef?
            var subroleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
            AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posRef)
            AXUIElementCopyAttributeValue(axWin, kAXSizeAttribute as CFString, &sizeRef)
            AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minRef)
            AXUIElementCopyAttributeValue(axWin, kAXSubroleAttribute as CFString, &subroleRef)
            var pt = CGPoint.zero
            var sz = CGSize.zero
            if let posRef { AXValueGetValue(posRef as! AXValue, .cgPoint, &pt) }
            if let sizeRef { AXValueGetValue(sizeRef as! AXValue, .cgSize, &sz) }
            let minimized = (minRef as? Bool) ?? false
            return AXWindowSnapshot(
                title: (titleRef as? String) ?? "",
                bounds: CGRect(origin: pt, size: sz),
                isMinimized: minimized,
                subrole: subroleRef as? String
            )
        }
    }

    public func windows(for bundleID: String?, ownerName: String? = nil) -> [WindowInfo] {
        windows.filter { win in
            if let bundleID, win.bundleIdentifier == bundleID { return true }
            if let ownerName, win.ownerName == ownerName { return true }
            return false
        }
    }

    // MARK: - AX Actions

    public func focusWindow(_ window: WindowInfo) {
        NSRunningApplication(processIdentifier: window.pid)?.unhide()
        NSRunningApplication(processIdentifier: window.pid)?.activate(options: [.activateIgnoringOtherApps])
        if let axWin = axWindowElement(for: window) {
            AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
    }

    public func minimizeWindow(_ window: WindowInfo) {
        guard let axWin = axWindowElement(for: window) else { return }
        AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    public func closeWindow(_ window: WindowInfo) {
        guard let axWin = axWindowElement(for: window) else { return }
        var closeButtonRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &closeButtonRef) == .success,
           let closeButton = closeButtonRef {
            AXUIElementPerformAction(closeButton as! AXUIElement, kAXPressAction as CFString)
        }
    }

    public func toggleZoomWindow(_ window: WindowInfo) {
        guard let axWin = axWindowElement(for: window) else { return }
        var zoomButtonRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWin, kAXZoomButtonAttribute as CFString, &zoomButtonRef) == .success,
           let zoomButton = zoomButtonRef {
            AXUIElementPerformAction(zoomButton as! AXUIElement, kAXPressAction as CFString)
        }
    }

    public func setWindowFrame(_ window: WindowInfo, cgFrame: CGRect) {
        guard let axWin = axWindowElement(for: window) else { return }
        var origin = cgFrame.origin
        var size = cgFrame.size
        if let posVal = AXValueCreate(.cgPoint, &origin),
           let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(axWin, kAXPositionAttribute as CFString, posVal)
            AXUIElementSetAttributeValue(axWin, kAXSizeAttribute as CFString, sizeVal)
            AXUIElementSetAttributeValue(axWin, kAXPositionAttribute as CFString, posVal)
        }
    }

    public func frontmostWindow() -> WindowInfo? {
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        return windows.first(where: { $0.pid == frontPID && $0.isOnScreen })
    }

    /// Resizes or shifts visible windows on `screen` so they do not overlap `barReservedRect` (in Cocoa screen coords).
    public func preventOverlap(on screen: NSScreen, position: ScreenPosition, reservedThickness: CGFloat, gap: CGFloat) {
        guard AXIsProcessTrusted() else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let screenVisible = screen.visibleFrame
        let screenID = screen.displayIDString

        var allowedCocoa = screenVisible
        switch position {
        case .bottom:
            let cut = reservedThickness + gap
            allowedCocoa.origin.y = max(allowedCocoa.origin.y, screen.frame.minY + cut)
            allowedCocoa.size.height = max(200, screenVisible.maxY - allowedCocoa.origin.y)
        case .left:
            let cut = reservedThickness + gap
            allowedCocoa.origin.x = max(allowedCocoa.origin.x, screen.frame.minX + cut)
            allowedCocoa.size.width = max(200, screenVisible.maxX - allowedCocoa.origin.x)
        case .right:
            let cut = reservedThickness + gap
            let maxX = min(screenVisible.maxX, screen.frame.maxX - cut)
            allowedCocoa.size.width = max(200, maxX - allowedCocoa.origin.x)
        }

        let allowedCG = CGRect(
            x: allowedCocoa.origin.x,
            y: primaryHeight - allowedCocoa.maxY,
            width: allowedCocoa.width,
            height: allowedCocoa.height
        )

        for win in windows where win.screenID == screenID && win.isOnScreen && !win.isFullscreen {
            var adjusted = win.bounds
            var changed = false

            if adjusted.maxY > allowedCG.maxY {
                let overflow = adjusted.maxY - allowedCG.maxY
                adjusted.size.height = max(200, adjusted.height - overflow)
                if adjusted.maxY > allowedCG.maxY {
                    adjusted.origin.y = max(allowedCG.minY, allowedCG.maxY - adjusted.height)
                }
                changed = true
            }
            if adjusted.minX < allowedCG.minX {
                adjusted.origin.x = allowedCG.minX
                adjusted.size.width = min(adjusted.width, allowedCG.width)
                changed = true
            }
            if adjusted.maxX > allowedCG.maxX {
                adjusted.size.width = max(200, allowedCG.maxX - adjusted.origin.x)
                changed = true
            }
            if changed {
                setWindowFrame(win, cgFrame: adjusted)
            }
        }
    }

    private func axWindowElement(for window: WindowInfo) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let appEl = AXUIElementCreateApplication(window.pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return nil
        }

        // Match by window title + bounds proximity
        for axWin in axWindows {
            var titleRef: CFTypeRef?
            var posRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef)
            AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posRef)
            var pt = CGPoint.zero
            if let posRef {
                AXValueGetValue(posRef as! AXValue, .cgPoint, &pt)
            }
            let axTitle = (titleRef as? String) ?? ""
            if axTitle == window.title && abs(pt.x - window.bounds.origin.x) < 4 && abs(pt.y - window.bounds.origin.y) < 4 {
                return axWin
            }
        }

        return axWindows.first { axWin in
            var posRef: CFTypeRef?
            AXUIElementCopyAttributeValue(axWin, kAXPositionAttribute as CFString, &posRef)
            var pt = CGPoint.zero
            if let posRef {
                AXValueGetValue(posRef as! AXValue, .cgPoint, &pt)
            }
            return abs(pt.x - window.bounds.origin.x) < 6 && abs(pt.y - window.bounds.origin.y) < 6
        } ?? axWindows.first
    }
}

public extension NSScreen {
    var displayIDString: String {
        let num = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return num.map { String($0.uint32Value) } ?? localizedName
    }

    /// Relative screen position tag ("left", "center", "right", etc.) matching Sidebar's `list_screens`.
    var relativePositionLabel: String {
        let all = NSScreen.screens
        if all.count <= 1 { return "center" }
        let sortedX = all.sorted { $0.frame.midX < $1.frame.midX }
        if self == sortedX.first { return "left" }
        if self == sortedX.last { return "right" }
        return "center"
    }
}

private extension CGRect {
    var area: CGFloat { isNull || isEmpty ? 0 : width * height }
}
