import AppKit
import SidebarCore
import SwiftUI

/// Translucent floating overlay showing the active screen-edge/corner SnapZone during window drags.
@MainActor
public final class SnapOverlayController {
    public static let shared = SnapOverlayController()

    private var overlayPanel: NSPanel?
    private var dragMonitor: Any?
    private var upMonitor: Any?
    private var dragStartPoint: CGPoint?
    private var dragStartWindow: WindowInfo?
    private var activeZone: SnapZone?
    private weak var store: SidebarStore?

    private init() {}

    public func start(store: SidebarStore) {
        self.store = store
        guard dragMonitor == nil else { return }

        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleDrag(at: NSEvent.mouseLocation)
            }
        }
        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseUp(at: NSEvent.mouseLocation)
            }
        }
    }

    public func stop() {
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor); self.dragMonitor = nil }
        if let upMonitor { NSEvent.removeMonitor(upMonitor); self.upMonitor = nil }
        hideOverlay()
    }

    private func handleDrag(at cocoaPoint: CGPoint) {
        guard let store,
              store.state.settings.windowSnapEnabled,
              store.state.settings.windowSnapShowLayoutsWhileDragging,
              AXIsProcessTrusted(),
              let primaryHeight = NSScreen.screens.first?.frame.height else {
            hideOverlay()
            return
        }

        if dragStartWindow == nil {
            WindowService.shared.refreshWindows()
            if let front = WindowService.shared.frontmostWindow() {
                let cgPoint = CGPoint(x: cocoaPoint.x, y: primaryHeight - cocoaPoint.y)
                if TitleBarDoubleClickService.isPointInTitleBar(cgPoint, windowBounds: front.bounds)
                    || CGRect(x: front.bounds.minX, y: front.bounds.minY, width: 74, height: 36).contains(cgPoint) == false && CGRect(x: front.bounds.minX, y: front.bounds.minY, width: front.bounds.width, height: 38).contains(cgPoint) {
                    dragStartWindow = front
                    dragStartPoint = cocoaPoint
                }
            }
        }

        guard dragStartWindow != nil else { return }

        let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoaPoint) }) ?? NSScreen.main
        guard let screen else {
            hideOverlay()
            return
        }

        guard let zone = WindowSnapService.shared.snapZone(
            atScreenPoint: cocoaPoint,
            screenFrame: screen.frame,
            quadrantEnabled: store.state.settings.windowSnapQuadrantSnappingEnabled
        ) else {
            activeZone = nil
            hideOverlay()
            return
        }

        if zone != activeZone {
            activeZone = zone
            let targetCG = WindowSnapService.snapFrame(
                for: zone,
                visibleCocoaFrame: screen.visibleFrame,
                primaryScreenHeight: primaryHeight
            )
            let targetCocoa = NSRect(
                x: targetCG.minX,
                y: primaryHeight - targetCG.maxY,
                width: targetCG.width,
                height: targetCG.height
            )
            showOverlay(frame: targetCocoa, zone: zone)
        }
    }

    private func handleMouseUp(at cocoaPoint: CGPoint) {
        defer {
            dragStartWindow = nil
            dragStartPoint = nil
            activeZone = nil
            hideOverlay()
        }
        guard let zone = activeZone,
              let win = dragStartWindow,
              let store,
              store.state.settings.windowSnapEnabled else {
            return
        }
        _ = cocoaPoint
        WindowSnapService.shared.snapWindow(win, to: zone)
    }

    private func showOverlay(frame: NSRect, zone: SnapZone) {
        let panel = overlayPanel ?? {
            let p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            overlayPanel = p
            return p
        }()

        panel.contentView = NSHostingView(rootView: SnapZonePreviewView(zone: zone))
        panel.setFrame(frame.insetBy(dx: 6, dy: 6), display: true)
        panel.orderFrontRegardless()
    }

    private func hideOverlay() {
        overlayPanel?.orderOut(nil)
    }
}

private struct SnapZonePreviewView: View {
    let zone: SnapZone

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.accentColor.opacity(0.18))
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 2.5)
            VStack(spacing: 4) {
                Image(systemName: "rectangle.split.2x2")
                    .font(.title2.weight(.semibold))
                Text(zoneLabel)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
        }
    }

    private var zoneLabel: String {
        switch zone {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .topLeftQuarter: return "Top Left"
        case .topRightQuarter: return "Top Right"
        case .bottomLeftQuarter: return "Bottom Left"
        case .bottomRightQuarter: return "Bottom Right"
        case .maximize: return "Maximize"
        default: return zone.rawValue
        }
    }
}
