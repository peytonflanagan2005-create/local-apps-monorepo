import AppKit
import Combine
import SidebarCore
import SwiftUI

/// Orchestrates multi-screen bar panels, collapsed pills, popovers, auto-hide edge watchers, overlap prevention, and hotkeys.
@MainActor
public final class BarCoordinator: ObservableObject {
    public let store: SidebarStore
    public let mcpServer: MCPServer

    private var barPanels: [String: FloatingBarPanel] = [:]
    private var barUIStates: [String: BarInteractionState] = [:]
    private var collapsedPanels: [String: FloatingBarPanel] = [:]
    private var edgeCatcherPanels: [String: FloatingBarPanel] = [:]
    private var popoverPanel: FloatingBarPanel?
    private var activePopoverKind: PopoverKind?
    private var popoverCancellables = Set<AnyCancellable>()
    private var settingsWindow: NSWindow?
    private let settingsViewModel = SettingsWindowViewModel()
    private var switcherWindow: FloatingBarPanel?
    private var iconDesignerWindow: NSWindow?

    private var hiddenScreens = Set<String>()
    private var manualHiddenScreens = Set<String>()
    private var visibleBarFrames: [String: NSRect] = [:]
    private var pendingAutoHideTasks: [String: Task<Void, Never>] = [:]
    private var autoHideMouseMonitor: Any?
    private var overlapTimer: Timer?
    private var weatherTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()
    private var clickOutsideMonitor: Any?

    public init(store: SidebarStore) {
        self.store = store
        self.mcpServer = MCPServer(store: store)
    }

    public func start() {
        ScriptingBridgeRegistry.coordinator = self
        WindowService.shared.startMonitoring(interval: 1.0)
        MultimediaService.shared.startMonitoring()
        WeatherService.shared.refresh(
            manualCity: store.state.sharedStyle.weatherManualLocation,
            provider: store.state.sharedStyle.weatherProvider
        )
        weatherTimer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                WeatherService.shared.refresh(
                    manualCity: self.store.state.sharedStyle.weatherManualLocation,
                    provider: self.store.state.sharedStyle.weatherProvider
                )
            }
        }

        DockTileHostClient.shared.syncRunningApps(
            ApplicationService.shared.runningApps,
            enabled: store.state.settings.liveAppIconsEnabled
        )
        ApplicationService.shared.$runningApps
            .receive(on: RunLoop.main)
            .sink { [weak self] apps in
                guard let self else { return }
                DockTileHostClient.shared.syncRunningApps(apps, enabled: self.store.state.settings.liveAppIconsEnabled)
            }
            .store(in: &cancellables)

        TitleBarDoubleClickService.shared.configure(enabled: store.state.settings.windowSnapTitleBarDoubleClickMaximize)
        if store.state.settings.windowSnapShowLayoutsWhileDragging {
            SnapOverlayController.shared.start(store: store)
        }

        HotKeyService.shared.onTrigger = { [weak self] actionID in
            self?.handleHotKey(actionID)
        }
        HotKeyService.shared.reload(bindings: store.shortcuts)

        if store.state.settings.hideNativeDockWhenRunning {
            DockService.shared.setNativeDockHidden(true, state: &store.state)
            store.persistState()
        }

        if store.state.settings.allowScripting {
            try? mcpServer.startHTTP()
        }

        UpstreamUpdateService.shared.startPeriodicSync(store: store)
        GitHubReleaseUpdaterService.shared.startAutoUpdateLoop(store: store)

        if store.state.settings.syncDockFoldersLocal {
            _ = try? store.importDockFoldersLocal()
            DockFoldersImportService.shared.startWatching { [weak self] in
                Task { @MainActor in
                    guard let self, self.store.state.settings.syncDockFoldersLocal else { return }
                    _ = try? self.store.importDockFoldersLocal()
                }
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildBars()
            }
        }

        store.$state
            .debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] newState in
                guard let self else { return }
                TitleBarDoubleClickService.shared.configure(enabled: newState.settings.windowSnapTitleBarDoubleClickMaximize)
                if newState.settings.windowSnapShowLayoutsWhileDragging {
                    SnapOverlayController.shared.start(store: self.store)
                } else {
                    SnapOverlayController.shared.stop()
                }
                DockTileHostClient.shared.syncRunningApps(
                    ApplicationService.shared.runningApps,
                    enabled: newState.settings.liveAppIconsEnabled
                )
                self.rebuildBars()
            }
            .store(in: &cancellables)

        overlapTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateOverlapAndAutoHide()
            }
        }

        autoHideMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                self?.handleMouseMovedForAutoHide(at: loc)
            }
        }

        rebuildBars()
    }

    public func shutdown() {
        overlapTimer?.invalidate()
        weatherTimer?.invalidate()
        if let autoHideMouseMonitor {
            NSEvent.removeMonitor(autoHideMouseMonitor)
            self.autoHideMouseMonitor = nil
        }
        for task in pendingAutoHideTasks.values { task.cancel() }
        pendingAutoHideTasks.removeAll()
        DockFoldersImportService.shared.stopWatching()
        UpstreamUpdateService.shared.stopPeriodicSync()
        GitHubReleaseUpdaterService.shared.stopAutoUpdateLoop()
        DockTileHostClient.shared.shutdown()
        TitleBarDoubleClickService.shared.stop()
        SnapOverlayController.shared.stop()
        mcpServer.stopHTTP()
        HotKeyService.shared.unregisterAll()
        if store.state.settings.hideNativeDockWhenRunning, let snapshot = store.state.dockBackupSnapshot {
            DockService.shared.restoreNativeDock(from: snapshot)
        }
    }

    public func rebuildBars() {
        let screens = NSScreen.screens
        let activeIDs = Set(screens.map(\.displayIDString))

        for (id, panel) in barPanels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            barPanels.removeValue(forKey: id)
            barUIStates.removeValue(forKey: id)
        }
        for (id, panel) in collapsedPanels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            collapsedPanels.removeValue(forKey: id)
        }
        for (id, panel) in edgeCatcherPanels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            edgeCatcherPanels.removeValue(forKey: id)
        }

        for screen in screens {
            let sid = screen.displayIDString
            if store.state.disabledScreenIDs.contains(sid) {
                barPanels[sid]?.orderOut(nil)
                collapsedPanels[sid]?.orderOut(nil)
                continue
            }

            let style = store.state.style(for: sid)
            if store.isCollapsed(screenID: sid) {
                barPanels[sid]?.orderOut(nil)
                showCollapsedPill(on: screen, style: style)
            } else {
                collapsedPanels[sid]?.orderOut(nil)
                showBar(on: screen, style: style)
            }
        }
    }

    private func showBar(on screen: NSScreen, style: ScreenStyle) {
        let sid = screen.displayIDString
        let panel = barPanels[sid] ?? {
            let p = FloatingBarPanel(contentRect: .zero)
            barPanels[sid] = p
            return p
        }()
        let uiState = barUIStates[sid] ?? {
            let s = BarInteractionState()
            barUIStates[sid] = s
            return s
        }()

        let rootView = BarView(
            screenID: sid,
            store: store,
            uiState: uiState,
            appService: ApplicationService.shared,
            windowService: WindowService.shared,
            batteryService: BatteryService.shared,
            weatherService: WeatherService.shared,
            controlsService: SystemControlsService.shared,
            mediaService: MultimediaService.shared,
            dockTileClient: DockTileHostClient.shared,
            onOpenPopover: { [weak self] kind, _ in
                self?.presentPopover(kind: kind, on: screen, style: style)
            },
            onDismissPopover: { [weak self] in
                self?.dismissPopover()
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onOpenWindowSwitcher: { [weak self] in
                self?.toggleWindowSwitcher()
            },
            onOpenIconDesigner: { [weak self] elementID in
                self?.openIconDesigner(for: elementID)
            },
            onClearView: { [weak self] action in
                self?.performClearView(action)
            },
            onLowerSidebar: { [weak self] in
                self?.toggleLowerRaise(screenID: sid)
            }
        )

        let raisedFrame: NSRect
        if let existingHosting = panel.contentView as? NSHostingView<BarView> {
            existingHosting.rootView = rootView
            existingHosting.invalidateIntrinsicContentSize()
            existingHosting.layoutSubtreeIfNeeded()
            raisedFrame = computeBarFrame(on: screen, style: style, fittingSize: existingHosting.fittingSize)
        } else {
            let hosting = NSHostingView(rootView: rootView)
            panel.contentView = hosting
            raisedFrame = computeBarFrame(on: screen, style: style, fittingSize: hosting.fittingSize)
        }

        visibleBarFrames[sid] = raisedFrame
        let isHidden = hiddenScreens.contains(sid) || manualHiddenScreens.contains(sid)
        applyBarVisibility(hidden: isHidden, on: screen, style: style, animated: false)
        panel.orderFrontRegardless()
    }

    public func isAnyBarHidden() -> Bool {
        !hiddenScreens.isEmpty || !manualHiddenScreens.isEmpty
    }

    /// Toggles Dock-style Auto-Hide (`always` <-> `disabled`) on the active or all screens.
    public func toggleAutoHideMode() {
        let current = store.state.sharedStyle.autoHideMode
        store.state.sharedStyle.autoHideMode = (current == .always) ? .disabled : .always
        for sid in store.state.screenStyles.keys {
            store.state.screenStyles[sid]?.autoHideMode = store.state.sharedStyle.autoHideMode
        }
        store.persistState()
        rebuildBars()
    }

    /// Immediately lowers or raises the Sidebar (when lowered, hovering the screen edge raises it back).
    public func toggleLowerRaise(screenID: String? = nil) {
        let targetScreen = screenID.flatMap { id in NSScreen.screens.first(where: { $0.displayIDString == id }) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }
        let sid = screen.displayIDString
        let style = store.state.style(for: sid)
        let currentlyHidden = hiddenScreens.contains(sid) || manualHiddenScreens.contains(sid)
        if currentlyHidden {
            manualHiddenScreens.remove(sid)
            hiddenScreens.remove(sid)
            applyBarVisibility(hidden: false, on: screen, style: style, animated: true)
        } else {
            manualHiddenScreens.insert(sid)
            applyBarVisibility(hidden: true, on: screen, style: style, animated: true)
        }
    }

    private func applyBarVisibility(hidden: Bool, on screen: NSScreen, style: ScreenStyle, animated: Bool) {
        let sid = screen.displayIDString
        guard let panel = barPanels[sid],
              let raisedFrame = visibleBarFrames[sid] else { return }

        if hidden {
            installEdgeCatcher(on: screen, style: style, visibleBarFrame: raisedFrame)
        } else {
            edgeCatcherPanels[sid]?.orderOut(nil)
        }

        let loweredFrame = WindowSnapService.autoHiddenBarFrame(
            visibleBarFrame: raisedFrame,
            screenFrame: screen.frame,
            position: style.screenPosition,
            peekVisiblePercentage: style.autoHidePeekVisiblePercentage
        )

        let targetFrame: NSRect
        let targetAlpha: CGFloat
        switch style.animationAutoHide {
        case .slide:
            targetFrame = hidden ? loweredFrame : raisedFrame
            targetAlpha = hidden ? (style.autoHidePeekVisiblePercentage > 0 ? 0.9 : 0.02) : 1.0
        case .fade:
            targetFrame = raisedFrame
            targetAlpha = hidden ? (style.peekWhenAutoHidden ? 0.25 : 0.02) : 1.0
        case .none:
            targetFrame = hidden ? loweredFrame : raisedFrame
            targetAlpha = hidden ? (style.autoHidePeekVisiblePercentage > 0 ? 0.9 : 0.02) : 1.0
        }

        if !animated || style.animationAutoHide == .none {
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = targetAlpha
            return
        }

        let duration = max(0.08, min(0.5, style.animationAutoHideDuration))
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = targetAlpha
        }
    }

    private func showCollapsedPill(on screen: NSScreen, style: ScreenStyle) {
        let sid = screen.displayIDString
        let panel = collapsedPanels[sid] ?? {
            let p = FloatingBarPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 32))
            collapsedPanels[sid] = p
            return p
        }()

        let pill = Button {
            self.store.setCollapsed(false, screenID: sid)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sidebar.squares.leading")
                Text("Sidebar").font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(VisualEffectBlurView(material: .hudWindow))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        panel.contentView = NSHostingView(rootView: pill)
        let origin = CGPoint(x: screen.frame.midX - 55, y: screen.frame.minY + 10)
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: 110, height: 30)), display: true)
        panel.orderFrontRegardless()
    }

    private func installEdgeCatcher(on screen: NSScreen, style: ScreenStyle, visibleBarFrame: NSRect) {
        let sid = screen.displayIDString
        let panel = edgeCatcherPanels[sid] ?? {
            let p = FloatingBarPanel(contentRect: .zero)
            p.alphaValue = 0.01
            edgeCatcherPanels[sid] = p
            return p
        }()

        let rect = WindowSnapService.edgeTriggerRect(
            screenFrame: screen.frame,
            visibleBarFrame: visibleBarFrame,
            position: style.screenPosition,
            limitToBar: style.limitAutoHideActivationAreaToBar,
            thickness: 8
        )

        let triggerView = Color.clear
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    self.scheduleAutoHideTransition(hidden: false, on: screen, style: style, delay: self.store.state.settings.autoHideShowDelay)
                }
            }
        panel.contentView = NSHostingView(rootView: triggerView)
        panel.setFrame(rect, display: true)
        panel.orderFrontRegardless()
    }

    private func handleMouseMovedForAutoHide(at mouseLoc: CGPoint) {
        for screen in NSScreen.screens {
            let sid = screen.displayIDString
            guard !store.state.disabledScreenIDs.contains(sid),
                  !store.isCollapsed(screenID: sid),
                  let visibleRect = visibleBarFrames[sid] else { continue }

            let style = store.state.style(for: sid)
            let triggerRect = WindowSnapService.edgeTriggerRect(
                screenFrame: screen.frame,
                visibleBarFrame: visibleRect,
                position: style.screenPosition,
                limitToBar: style.limitAutoHideActivationAreaToBar,
                thickness: 8
            )
            let currentlyHidden = hiddenScreens.contains(sid) || manualHiddenScreens.contains(sid)

            if currentlyHidden {
                if triggerRect.insetBy(dx: -2, dy: -2).contains(mouseLoc) {
                    scheduleAutoHideTransition(hidden: false, on: screen, style: style, delay: store.state.settings.autoHideShowDelay)
                }
            } else if style.autoHideMode == .always {
                let keepAlive = visibleRect.insetBy(dx: -16, dy: -16).contains(mouseLoc)
                    || (popoverPanel?.isVisible == true)
                    || (barUIStates[sid]?.draggingItemID != nil)
                if keepAlive {
                    pendingAutoHideTasks[sid]?.cancel()
                } else {
                    scheduleAutoHideTransition(hidden: true, on: screen, style: style, delay: store.state.settings.autoHideHideDelay)
                }
            }
        }
    }

    private func scheduleAutoHideTransition(hidden: Bool, on screen: NSScreen, style: ScreenStyle, delay: Double) {
        let sid = screen.displayIDString
        let currentlyHidden = hiddenScreens.contains(sid) || manualHiddenScreens.contains(sid)
        if hidden == currentlyHidden { return }

        pendingAutoHideTasks[sid]?.cancel()
        pendingAutoHideTasks[sid] = Task { @MainActor [weak self] in
            if delay > 0.01 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard let self, !Task.isCancelled else { return }
            if hidden {
                if self.popoverPanel?.isVisible == true || self.barUIStates[sid]?.draggingItemID != nil {
                    return
                }
                self.hiddenScreens.insert(sid)
            } else {
                self.hiddenScreens.remove(sid)
                self.manualHiddenScreens.remove(sid)
            }
            self.applyBarVisibility(hidden: hidden, on: screen, style: style, animated: true)
        }
    }

    private func computeBarFrame(on screen: NSScreen, style: ScreenStyle, fittingSize: NSSize) -> NSRect {
        let vf = screen.frame
        let offset = CGFloat(style.screenSideOffset)
        let thickness = CGFloat(max(44, style.iconSize + 18))

        switch style.screenPosition {
        case .bottom:
            let width: CGFloat
            switch style.barWidthMode {
            case .full: width = vf.width - (offset * 2)
            case .custom: width = min(vf.width - (offset * 2), CGFloat(style.barWidth))
            case .dynamic: width = min(vf.width - (offset * 2), max(260, fittingSize.width + 16))
            }
            let x: CGFloat
            switch style.barAlignment {
            case .start: x = vf.minX + offset
            case .center: x = vf.midX - (width / 2)
            case .end: x = vf.maxX - width - offset
            }
            return NSRect(x: x, y: vf.minY + offset, width: width, height: thickness)

        case .left:
            let height = style.barWidthMode == .full ? vf.height - (offset * 2) : min(vf.height - 80, max(320, fittingSize.height + 16))
            let width: CGFloat = style.applicationDisplayStyle == .ungroupedLabeled ? 180 : thickness
            return NSRect(x: vf.minX + offset, y: vf.midY - height / 2, width: width, height: height)

        case .right:
            let height = style.barWidthMode == .full ? vf.height - (offset * 2) : min(vf.height - 80, max(320, fittingSize.height + 16))
            let width: CGFloat = style.applicationDisplayStyle == .ungroupedLabeled ? 180 : thickness
            return NSRect(x: vf.maxX - width - offset, y: vf.midY - height / 2, width: width, height: height)
        }
    }

    private func evaluateOverlapAndAutoHide() {
        let mouseLoc = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            let sid = screen.displayIDString
            let style = store.state.style(for: sid)
            let thickness = CGFloat(max(44, style.iconSize + 18)) + CGFloat(style.screenSideOffset)

            if store.state.settings.preventOverlapping && !store.isCollapsed(screenID: sid) {
                WindowService.shared.preventOverlap(
                    on: screen,
                    position: style.screenPosition,
                    reservedThickness: thickness,
                    gap: CGFloat(store.state.settings.preventOverlappingGap)
                )
            }

            guard let visibleRect = visibleBarFrames[sid] else { continue }
            let triggerRect = WindowSnapService.edgeTriggerRect(
                screenFrame: screen.frame,
                visibleBarFrame: visibleRect,
                position: style.screenPosition,
                limitToBar: style.limitAutoHideActivationAreaToBar,
                thickness: 8
            )

            switch style.autoHideMode {
            case .disabled:
                if !manualHiddenScreens.contains(sid) && hiddenScreens.contains(sid) {
                    hiddenScreens.remove(sid)
                    applyBarVisibility(hidden: false, on: screen, style: style, animated: true)
                }
            case .always:
                let keepAlive = visibleRect.insetBy(dx: -16, dy: -16).contains(mouseLoc)
                    || triggerRect.insetBy(dx: -2, dy: -2).contains(mouseLoc)
                    || (popoverPanel?.isVisible == true)
                    || (barUIStates[sid]?.draggingItemID != nil)
                if keepAlive {
                    if hiddenScreens.contains(sid) {
                        hiddenScreens.remove(sid)
                        applyBarVisibility(hidden: false, on: screen, style: style, animated: true)
                    }
                } else if !hiddenScreens.contains(sid) {
                    hiddenScreens.insert(sid)
                    applyBarVisibility(hidden: true, on: screen, style: style, animated: true)
                }
            case .overlap:
                let keepAlive = visibleRect.insetBy(dx: -12, dy: -12).contains(mouseLoc)
                    || triggerRect.insetBy(dx: -2, dy: -2).contains(mouseLoc)
                    || (popoverPanel?.isVisible == true)
                    || (barUIStates[sid]?.draggingItemID != nil)
                if keepAlive {
                    if hiddenScreens.contains(sid) {
                        hiddenScreens.remove(sid)
                        applyBarVisibility(hidden: false, on: screen, style: style, animated: true)
                    }
                } else {
                    let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
                    let barCG = CGRect(x: visibleRect.minX, y: primaryH - visibleRect.maxY, width: visibleRect.width, height: visibleRect.height)
                    let overlapped = WindowService.shared.windows.contains {
                        $0.screenID == sid && $0.isOnScreen && $0.bounds.intersects(barCG)
                    }
                    if overlapped && !hiddenScreens.contains(sid) {
                        hiddenScreens.insert(sid)
                        applyBarVisibility(hidden: true, on: screen, style: style, animated: true)
                    } else if !overlapped && hiddenScreens.contains(sid) && !manualHiddenScreens.contains(sid) {
                        hiddenScreens.remove(sid)
                        applyBarVisibility(hidden: false, on: screen, style: style, animated: true)
                    }
                }
            }
        }
    }

    public func presentPopover(kind: PopoverKind, on screen: NSScreen, style: ScreenStyle) {
        if activePopoverKind == kind, let existing = popoverPanel, existing.isVisible {
            dismissPopover()
            return
        }
        dismissPopover()
        activePopoverKind = kind
        WindowService.shared.refreshWindows()
        let panel = FloatingBarPanel(contentRect: .zero, canBecomeKey: true)
        let vm = PopoverViewModel()
        if case .folderPeek(_, let url) = kind {
            do {
                vm.folderEntries = try FolderPeekService.shared.listContents(of: url, sortBy: vm.folderSortBy)
                vm.folderErrorMessage = nil
            } catch {
                vm.folderErrorMessage = error.localizedDescription
            }
        }
        let anchorMouse = NSEvent.mouseLocation
        let visible = screen.visibleFrame
        let maxW = max(280, min(780, visible.width - 24))
        let maxH = max(240, min(680, visible.height - 64))
        let host = PopoverHostView(
            kind: kind,
            viewModel: vm,
            store: store,
            windowService: WindowService.shared,
            appService: ApplicationService.shared,
            calendarService: CalendarService.shared,
            weatherService: WeatherService.shared,
            batteryService: BatteryService.shared,
            controlsService: SystemControlsService.shared,
            mediaService: MultimediaService.shared,
            maxWidth: maxW,
            maxHeight: maxH,
            onSwitchPopover: { [weak self] nextKind in
                self?.presentPopover(kind: nextKind, on: screen, style: style)
            },
            onDismiss: { [weak self] in
                self?.dismissPopover()
            }
        )
        let hosting = NSHostingView(rootView: host)
        hosting.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        panel.contentView = hosting
        popoverPanel = panel

        let reposition: () -> Void = { [weak self, weak panel, weak hosting] in
            guard let self, let panel, let hosting else { return }
            hosting.invalidateIntrinsicContentSize()
            hosting.layoutSubtreeIfNeeded()
            let size = hosting.fittingSize
            let barFrame = self.barPanels[screen.displayIDString]?.frame ?? screen.frame
            let target = WindowSnapService.clampedPopoverRect(
                position: style.screenPosition,
                barFrame: barFrame,
                visibleFrame: screen.visibleFrame,
                preferredSize: size,
                anchorPoint: anchorMouse,
                margin: 10
            )
            panel.setFrame(target, display: true)
        }

        reposition()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            reposition()
        }

        vm.objectWillChange
            .debounce(for: .milliseconds(45), scheduler: RunLoop.main)
            .sink { _ in
                reposition()
            }
            .store(in: &popoverCancellables)

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let pop = self.popoverPanel else { return }
            if !pop.frame.contains(NSEvent.mouseLocation) {
                self.dismissPopover()
            }
        }
    }

    public func dismissPopover() {
        popoverCancellables.removeAll()
        activePopoverKind = nil
        popoverPanel?.orderOut(nil)
        popoverPanel = nil
        if let monitor = clickOutsideMonitor {
            NSEvent.removeMonitor(monitor)
            clickOutsideMonitor = nil
        }
    }

    public func openSettings() {
        Task { await PermissionService.shared.refreshLive() }
        if let win = settingsWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = SettingsWindowView(
            viewModel: settingsViewModel,
            store: store,
            permissions: PermissionService.shared,
            mcpServer: mcpServer,
            onSyncDock: { [weak self] hide in
                guard let self else { return }
                DockService.shared.setNativeDockHidden(hide, state: &self.store.state)
                self.store.persistState()
            },
            onApplyLayouts: { [weak self] in
                self?.rebuildBars()
            }
        )
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "SidebarLocal Settings"
        win.center()
        win.isReleasedWhenClosed = false
        win.contentView = NSHostingView(rootView: view)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = win
    }

    public func toggleWindowSwitcher() {
        if let sw = switcherWindow, sw.isVisible {
            sw.orderOut(nil)
            return
        }
        WindowService.shared.refreshWindows()
        let panel = FloatingBarPanel(contentRect: .zero, canBecomeKey: true)
        let view = WindowSwitcherView(
            viewModel: WindowSwitcherViewModel(),
            windowService: WindowService.shared,
            appService: ApplicationService.shared,
            onClose: { [weak panel] in
                panel?.orderOut(nil)
            }
        )
        panel.contentView = NSHostingView(rootView: view)
        panel.setFrame(NSRect(x: 0, y: 0, width: 680, height: 440), display: true)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        switcherWindow = panel
    }

    public func openIconDesigner(for elementID: UUID) {
        let view = IconDesignerView(
            elementID: elementID,
            viewModel: IconDesignerViewModel(),
            store: store
        ) { [weak self] in
            self?.iconDesignerWindow?.close()
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Icon Designer"
        win.center()
        win.contentView = NSHostingView(rootView: view)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        iconDesignerWindow = win
    }

    private func performClearView(_ action: ClearViewAction) {
        WindowService.shared.refreshWindows()
        switch action {
        case .showDesktop, .minimizeAll:
            for win in WindowService.shared.windows where win.isOnScreen {
                WindowService.shared.minimizeWindow(win)
            }
        case .hideOthers:
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isActive {
                app.hide()
            }
        }
    }

    private func handleHotKey(_ actionID: String) {
        switch actionID {
        case "bar.toggleCollapse":
            let anyExpanded = NSScreen.screens.contains { !store.isCollapsed(screenID: $0.displayIDString) }
            store.setCollapsed(anyExpanded)
        case "bar.toggleVisibility":
            toggleLowerRaise()
        case "windowSnap.leftHalf":
            WindowSnapService.shared.snapFrontmostWindow(to: .leftHalf)
        case "windowSnap.rightHalf":
            WindowSnapService.shared.snapFrontmostWindow(to: .rightHalf)
        case "windowSnap.topHalf":
            WindowSnapService.shared.snapFrontmostWindow(to: .topHalf)
        case "windowSnap.bottomHalf":
            WindowSnapService.shared.snapFrontmostWindow(to: .bottomHalf)
        case "windowSnap.maximize":
            WindowSnapService.shared.snapFrontmostWindow(to: .maximize)
        case "windowSnap.restore":
            WindowSnapService.shared.restoreFrontmostWindow()
        case "windowSwitcher.open":
            toggleWindowSwitcher()
        default:
            if let binding = store.shortcuts.first(where: { $0.id == actionID }),
               let bundleID = binding.targetBundleID {
                ApplicationService.shared.launchOrActivate(bundleID: bundleID, path: nil)
            }
        }
    }
}
