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
    private var bigPreviewPanel: FloatingBarPanel?
    private var activePopoverKind: PopoverKind?
    private var popoverCancellables = Set<AnyCancellable>()
    private var settingsWindow: NSWindow?
    private let settingsViewModel = SettingsWindowViewModel()
    private var switcherWindow: FloatingBarPanel?
    private var iconDesignerWindow: NSWindow?

    private var hiddenScreens = Set<String>()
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

        overlapTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateOverlapAndAutoHide()
            }
        }

        rebuildBars()
    }

    public func shutdown() {
        overlapTimer?.invalidate()
        weatherTimer?.invalidate()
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
            }
        )

        if let existingHosting = panel.contentView as? NSHostingView<BarView> {
            existingHosting.rootView = rootView
            existingHosting.invalidateIntrinsicContentSize()
            existingHosting.layoutSubtreeIfNeeded()
            let frame = computeBarFrame(on: screen, style: style, fittingSize: existingHosting.fittingSize)
            panel.setFrame(frame, display: true)
        } else {
            let hosting = NSHostingView(rootView: rootView)
            panel.contentView = hosting
            let frame = computeBarFrame(on: screen, style: style, fittingSize: hosting.fittingSize)
            panel.setFrame(frame, display: true)
        }

        if hiddenScreens.contains(sid) {
            panel.alphaValue = style.peekWhenAutoHidden ? 0.25 : 0.01
            installEdgeCatcher(on: screen, style: style)
        } else {
            panel.alphaValue = 1.0
            edgeCatcherPanels[sid]?.orderOut(nil)
        }
        panel.orderFrontRegardless()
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

    private func installEdgeCatcher(on screen: NSScreen, style: ScreenStyle) {
        let sid = screen.displayIDString
        let panel = edgeCatcherPanels[sid] ?? {
            let p = FloatingBarPanel(contentRect: .zero)
            p.alphaValue = 0.01
            edgeCatcherPanels[sid] = p
            return p
        }()

        let thickness: CGFloat = 6
        let rect: NSRect
        switch style.screenPosition {
        case .bottom:
            rect = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: thickness)
        case .left:
            rect = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: thickness, height: screen.frame.height)
        case .right:
            rect = NSRect(x: screen.frame.maxX - thickness, y: screen.frame.minY, width: thickness, height: screen.frame.height)
        }

        let triggerView = Color.clear
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    self.hiddenScreens.remove(sid)
                    self.rebuildBars()
                }
            }
        panel.contentView = NSHostingView(rootView: triggerView)
        panel.setFrame(rect, display: true)
        panel.orderFrontRegardless()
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

            switch style.autoHideMode {
            case .disabled:
                hiddenScreens.remove(sid)
            case .always:
                let mouseLoc = NSEvent.mouseLocation
                if let barRect = barPanels[sid]?.frame, barRect.insetBy(dx: -12, dy: -12).contains(mouseLoc) {
                    hiddenScreens.remove(sid)
                } else {
                    hiddenScreens.insert(sid)
                }
            case .overlap:
                let mouseLoc = NSEvent.mouseLocation
                if let barRect = barPanels[sid]?.frame {
                    if barRect.contains(mouseLoc) {
                        hiddenScreens.remove(sid)
                    } else {
                        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
                        let barCG = CGRect(x: barRect.minX, y: primaryH - barRect.maxY, width: barRect.width, height: barRect.height)
                        let overlapped = WindowService.shared.windows.contains {
                            $0.screenID == sid && $0.isOnScreen && $0.bounds.intersects(barCG)
                        }
                        if overlapped { hiddenScreens.insert(sid) } else { hiddenScreens.remove(sid) }
                    }
                }
            }
        }
        for (sid, panel) in barPanels {
            let style = store.state.style(for: sid)
            panel.alphaValue = hiddenScreens.contains(sid) ? (style.peekWhenAutoHidden ? 0.25 : 0.01) : 1.0
        }
    }

    public func presentPopover(kind: PopoverKind, on screen: NSScreen, style: ScreenStyle) {
        if activePopoverKind == kind, let existing = popoverPanel, existing.isVisible {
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
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            reposition()
        }

        vm.objectWillChange
            .debounce(for: .milliseconds(45), scheduler: RunLoop.main)
            .sink { [weak self, weak vm] _ in
                reposition()
                if let self, let vm {
                    self.updateBigPreviewPanel(viewModel: vm, on: screen)
                }
            }
            .store(in: &popoverCancellables)

        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let pop = self.popoverPanel else { return }
            if !pop.frame.contains(NSEvent.mouseLocation) {
                self.dismissPopover()
            }
        }
    }

    private func updateBigPreviewPanel(viewModel: PopoverViewModel, on screen: NSScreen) {
        guard store.state.settings.showBigPreview,
              let pop = popoverPanel,
              pop.isVisible,
              let wid = viewModel.hoveredWindowID,
              let image = viewModel.bigPreviewThumbnail
                ?? viewModel.windowThumbnails[wid]
                ?? ScreenCaptureService.shared.cachedThumbnail(for: wid) else {
            bigPreviewPanel?.orderOut(nil)
            return
        }

        let title = ScreenCaptureService.shared.liveWindowTitles[wid]
            ?? WindowService.shared.windows.first(where: { $0.windowID == wid })?.title
            ?? ""

        let previewPanel = bigPreviewPanel ?? {
            let p = FloatingBarPanel(contentRect: .zero, canBecomeKey: false)
            p.ignoresMouseEvents = true
            bigPreviewPanel = p
            return p
        }()

        let view = BigWindowPreviewOverlayView(image: image, title: title)
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        previewPanel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize

        let vis = screen.visibleFrame
        let margin: CGFloat = 10
        let x = max(vis.minX + margin, min(vis.maxX - size.width - margin, pop.frame.midX - size.width / 2))
        let aboveY = pop.frame.maxY + 8
        let y = (aboveY + size.height <= vis.maxY - margin)
            ? aboveY
            : max(vis.minY + margin, pop.frame.minY - size.height - 8)

        previewPanel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
        previewPanel.orderFrontRegardless()
    }

    public func dismissPopover() {
        popoverCancellables.removeAll()
        activePopoverKind = nil
        bigPreviewPanel?.orderOut(nil)
        bigPreviewPanel = nil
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
            let sid = NSScreen.main?.displayIDString ?? ""
            if hiddenScreens.contains(sid) { hiddenScreens.remove(sid) } else { hiddenScreens.insert(sid) }
            rebuildBars()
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
