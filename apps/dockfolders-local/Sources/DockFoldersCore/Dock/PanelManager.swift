import AppKit
import Foundation
import SwiftUI

public final class PanelManager: ObservableObject, DockObserverDelegate {
    private let folderStore: FolderStore
    private let settingsManager: SettingsManager
    private let dockObserver = DockObserver()

    @Published public private(set) var openFolderID: UUID?
    private var panel: NSPanel?
    private var outsideClickMonitor: Any?
    private var keyDownMonitor: Any?
    private var outsideClickSuppressionUntil: Date = .distantPast
    private var lastToggleTime: Date = .distantPast
    private var currentAnchorAppKitFrame: CGRect?
    private let selectionState = PanelSelectionState()

    public init(folderStore: FolderStore, settingsManager: SettingsManager) {
        self.folderStore = folderStore
        self.settingsManager = settingsManager
        self.dockObserver.delegate = self
    }

    public func start() {
        dockObserver.start()
        NSLog("[PanelManager] Started PanelManager")
    }

    public func stop() {
        dockObserver.stop()
        collapse()
    }

    public func dockObserver(_ observer: DockObserver, didTrigger trigger: GestureTrigger, on hit: DockItemHit) {
        guard let folder = matchingFolder(for: hit.appPath) else { return }
        let map = folder.settings.useGlobalGestures
            ? settingsManager.gestureMap
            : (folder.settings.gestureOverrides ?? settingsManager.gestureMap)
        let action = map.action(for: trigger)
        execute(action: action, for: folder, dockItemFrame: hit.frame)
    }

    public func dockObserverDidUnhover(_ observer: DockObserver) {
        // Optional auto-collapse on unhover if configured
    }

    public func execute(action: GestureAction, for folder: DockFolder, dockItemFrame: CGRect?) {
        switch action {
        case .nothing:
            break
        case .toggle:
            let now = Date()
            if now.timeIntervalSince(lastToggleTime) < 0.25 {
                return
            }
            lastToggleTime = now
            if openFolderID == folder.id {
                collapse()
            } else {
                expand(folder: folder, anchorFrame: dockItemFrame)
            }
        case .expand:
            expand(folder: folder, anchorFrame: dockItemFrame)
        case .collapse:
            if openFolderID == folder.id {
                collapse()
            }
        case .openPinnedApp:
            if folder.settings.pinnedAppEnabled,
               let bundleID = folder.settings.pinnedAppBundleID,
               let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.open(appURL)
            } else if let first = folder.sortedApps().first {
                NSWorkspace.shared.open(URL(fileURLWithPath: first.appPath))
            }
        case .openInFinder:
            if let path = folder.placeholderAppPath {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
    }

    public func expand(folder: DockFolder, anchorFrame: CGRect? = nil) {
        if openFolderID == folder.id, let existingPanel = panel, existingPanel.isVisible {
            return
        }
        collapse()

        let width: CGFloat = folder.settings.expandedLayoutStyle == .list ? 280 : 340
        let height: CGFloat = 340

        selectionState.selectedIndex = 0
        let contentView = FolderPanelView(
            folder: folder,
            selectionState: selectionState,
            onOpenItem: { [weak self] item in
                NSWorkspace.shared.open(URL(fileURLWithPath: item.appPath))
                self?.collapse()
            },
            onOpenInFinder: { [weak self] in
                if let path = folder.placeholderAppPath {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                self?.collapse()
            },
            onClose: { [weak self] in
                self?.collapse()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .popUpMenu
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.contentView = hosting

        let origin = computeOrigin(panelSize: NSSize(width: width, height: height), dockFrame: anchorFrame)
        newPanel.setFrameOrigin(origin)
        newPanel.orderFrontRegardless()

        panel = newPanel
        openFolderID = folder.id
        outsideClickSuppressionUntil = Date().addingTimeInterval(0.35)
        currentAnchorAppKitFrame = anchorFrame.map { appKitRect(fromAXRect: $0) }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            if Date() < self.outsideClickSuppressionUntil {
                return
            }
            let screenLoc = NSEvent.mouseLocation
            if let anchorRect = self.currentAnchorAppKitFrame, anchorRect.insetBy(dx: -6, dy: -6).contains(screenLoc) {
                return
            }
            if !panel.frame.contains(screenLoc) {
                self.collapse()
            }
        }

        let items = folder.sortedApps()
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !items.isEmpty else { return event }
            switch event.keyCode {
            case 53: // Escape
                self.collapse()
                return nil
            case 36, 76: // Return / Enter
                let idx = min(max(0, self.selectionState.selectedIndex), items.count - 1)
                NSWorkspace.shared.open(URL(fileURLWithPath: items[idx].appPath))
                self.collapse()
                return nil
            case 123, 126: // Left / Up
                self.selectionState.selectedIndex = max(0, self.selectionState.selectedIndex - 1)
                return nil
            case 124, 125: // Right / Down
                self.selectionState.selectedIndex = min(items.count - 1, self.selectionState.selectedIndex + 1)
                return nil
            default:
                return event
            }
        }
    }

    public func collapse() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
        if let keyMonitor = keyDownMonitor {
            NSEvent.removeMonitor(keyMonitor)
            keyDownMonitor = nil
        }
        panel?.close()
        panel = nil
        openFolderID = nil
        currentAnchorAppKitFrame = nil
    }

    private func appKitRect(fromAXRect axRect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? (NSScreen.main?.frame.height ?? 0)
        return CGRect(
            x: axRect.minX,
            y: primaryHeight - axRect.maxY,
            width: axRect.width,
            height: axRect.height
        )
    }

    private func matchingFolder(for dockAppPath: String) -> DockFolder? {
        let normalized = URL(fileURLWithPath: dockAppPath).standardizedFileURL.path
        return folderStore.folders.first { folder in
            guard let path = folder.placeholderAppPath else { return false }
            return URL(fileURLWithPath: path).standardizedFileURL.path == normalized
        }
    }

    private func computeOrigin(panelSize: NSSize, dockFrame: CGRect?) -> NSPoint {
        guard let screen = NSScreen.main else { return NSPoint(x: 200, y: 200) }
        guard let dockFrame else {
            return NSPoint(
                x: screen.visibleFrame.midX - panelSize.width / 2,
                y: screen.visibleFrame.minY + 16
            )
        }
        // AX coordinates have origin at top-left of primary screen; convert to AppKit bottom-left
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let appKitMinY = primaryHeight - dockFrame.maxY
        let x = max(screen.visibleFrame.minX + 12, min(dockFrame.midX - panelSize.width / 2, screen.visibleFrame.maxX - panelSize.width - 12))
        let y = max(screen.visibleFrame.minY + 12, appKitMinY + dockFrame.height + 12)
        return NSPoint(x: x, y: y)
    }
}
