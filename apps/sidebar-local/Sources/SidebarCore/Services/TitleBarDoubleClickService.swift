import AppKit
import ApplicationServices
import Foundation

/// Monitors global double-clicks on window titlebars to toggle maximize/restore via WindowSnapService.
@MainActor
public final class TitleBarDoubleClickService {
    public static let shared = TitleBarDoubleClickService()

    private var monitor: Any?
    private var enabled = false

    private init() {}

    public func configure(enabled: Bool) {
        self.enabled = enabled
        if enabled {
            startIfNeeded()
        } else {
            stop()
        }
    }

    private func startIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            guard event.clickCount == 2 else { return }
            Task { @MainActor [weak self] in
                self?.handleDoubleClick(at: NSEvent.mouseLocation)
            }
        }
    }

    public func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handleDoubleClick(at cocoaPoint: CGPoint) {
        guard enabled,
              AXIsProcessTrusted(),
              let primaryHeight = NSScreen.screens.first?.frame.height else {
            return
        }

        WindowService.shared.refreshWindows()
        guard let win = WindowService.shared.frontmostWindow() else { return }

        // Convert Cocoa bottom-left cursor location to CG top-left coordinates to match WindowInfo.bounds
        let cgPoint = CGPoint(x: cocoaPoint.x, y: primaryHeight - cocoaPoint.y)
        guard Self.isPointInTitleBar(cgPoint, windowBounds: win.bounds) else {
            return
        }

        let targetScreen = NSScreen.screens.first(where: { $0.displayIDString == win.screenID }) ?? NSScreen.main
        if let screen = targetScreen {
            let visibleCG = WindowSnapService.snapFrame(
                for: .maximize,
                visibleCocoaFrame: screen.visibleFrame,
                primaryScreenHeight: primaryHeight
            )
            let alreadyMaximized = abs(win.bounds.width - visibleCG.width) < 12 && abs(win.bounds.height - visibleCG.height) < 12
            if alreadyMaximized {
                WindowSnapService.shared.restoreFrontmostWindow()
                return
            }
        }
        WindowSnapService.shared.snapWindow(win, to: .maximize)
    }

    /// Pure geometry hit-test checking if `cgPoint` lies inside the top 34pt titlebar band excluding macOS traffic-light buttons.
    nonisolated public static func isPointInTitleBar(_ cgPoint: CGPoint, windowBounds: CGRect) -> Bool {
        let titleBarRect = CGRect(
            x: windowBounds.minX + 74,
            y: windowBounds.minY,
            width: max(0, windowBounds.width - 74),
            height: min(36, windowBounds.height)
        )
        return titleBarRect.contains(cgPoint)
    }
}
