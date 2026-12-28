import AppKit
import SidebarCore
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case style = "Style & Themes"
    case applications = "Applications"
    case windowSnap = "Window Layouts"
    case workspaces = "Workspaces & Backups"
    case shortcuts = "Shortcuts"
    case upstream = "Upstream Updates"
    case expert = "Expert & AI"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .style: return "paintbrush"
        case .applications: return "square.grid.2x2"
        case .windowSnap: return "rectangle.split.2x2"
        case .workspaces: return "archivebox"
        case .shortcuts: return "command"
        case .upstream: return "arrow.triangle.2.circlepath"
        case .expert: return "wrench.and.screwdriver"
        }
    }
}

@MainActor
public final class SettingsWindowViewModel: ObservableObject {
    @Published public var selectedTab: SettingsTab = .general
    @Published public var selectedScreenID: String = NSScreen.main?.displayIDString ?? ""
    @Published public var newWorkspaceName: String = ""
    @Published public var backupStatusMessage: String?
    public init() {}
}

public struct SettingsWindowView: View {
    @ObservedObject public var viewModel: SettingsWindowViewModel
    @ObservedObject public var store: SidebarStore
    @ObservedObject public var permissions: PermissionService
    @ObservedObject public var upstreamService: UpstreamUpdateService = .shared
    @ObservedObject public var githubUpdater: GitHubReleaseUpdaterService = .shared
    public let mcpServer: MCPServer
    public let onSyncDock: (Bool) -> Void
    public let onApplyLayouts: () -> Void

    public init(
        viewModel: SettingsWindowViewModel,
        store: SidebarStore,
        permissions: PermissionService,
        mcpServer: MCPServer,
        onSyncDock: @escaping (Bool) -> Void,
        onApplyLayouts: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.store = store
        self.permissions = permissions
        self.mcpServer = mcpServer
        self.onSyncDock = onSyncDock
        self.onApplyLayouts = onApplyLayouts
    }

    public var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: Binding<SettingsTab?>(
                get: { viewModel.selectedTab },
                set: { if let v = $0 { viewModel.selectedTab = v } }
            )) { tab in
                Label(tab.rawValue, systemImage: tab.symbol)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch viewModel.selectedTab {
                    case .general: generalSection
                    case .style: styleSection
                    case .applications: applicationsSection
                    case .windowSnap: windowSnapSection
                    case .workspaces: workspacesAndBackupsSection
                    case .shortcuts: shortcutsSection
                    case .upstream: upstreamUpdatesSection
                    case .expert: expertSection
                    }
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 780, minHeight: 540)
        .onAppear {
            Task { await permissions.refreshLive() }
        }
        .onChange(of: viewModel.selectedTab) { tab in
            if tab == .general {
                Task { await permissions.refreshLive() }
            }
        }
        .onChange(of: store.state) { _ in
            store.persistState()
            onApplyLayouts()
        }
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("General").font(.title2.bold())

            GroupBox("Integration & Startup") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Individual styling per screen", isOn: $store.state.settings.individualStylingPerScreen)
                    Toggle("Show SidebarLocal icon in menu bar", isOn: $store.state.settings.showIconInMenuBar)
                    Toggle("Hide macOS Dock while SidebarLocal runs", isOn: Binding(
                        get: { store.state.settings.hideNativeDockWhenRunning },
                        set: { newVal in
                            store.state.settings.hideNativeDockWhenRunning = newVal
                            onSyncDock(newVal)
                        }
                    ))
                    Toggle("Prevent windows from overlapping Sidebar", isOn: $store.state.settings.preventOverlapping)
                    Toggle("Live sync with DockFoldersLocal (folders.json)", isOn: $store.state.settings.syncDockFoldersLocal)
                    HStack {
                        Button("Import macOS Dock Apps") {
                            let res = store.importDockApps()
                            viewModel.backupStatusMessage = "Imported \(res.added.count) Dock apps (\(res.alreadyPinned.count) already pinned)."
                        }
                        Button("Import DockFoldersLocal Folders") {
                            do {
                                let count = try store.importDockFoldersLocal()
                                viewModel.backupStatusMessage = "Imported \(count) folder(s) as Stacks."
                            } catch {
                                viewModel.backupStatusMessage = "Could not import DockFoldersLocal: \(error.localizedDescription)"
                            }
                        }
                        if let msg = viewModel.backupStatusMessage {
                            Text(msg).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("Permissions") {
                VStack(alignment: .leading, spacing: 8) {
                    permissionRow("Accessibility (window control & badges)", granted: permissions.status.accessibility, pane: .accessibility) {
                        permissions.requestAccessibilityPrompt()
                    }
                    permissionRow("Screen Recording (live window previews)", granted: permissions.status.screenRecording, pane: .screenRecording) {
                        permissions.requestScreenRecordingPrompt()
                    }
                    permissionRow("Calendars (agenda & quick-add)", granted: permissions.status.calendar, pane: .calendars) {
                        Task { await CalendarService.shared.requestAccess(); await permissions.refreshLive() }
                    }
                    permissionRow("Reminders (tasks & app context)", granted: permissions.status.reminders, pane: .reminders) {
                        Task { await CalendarService.shared.requestAccess(); await permissions.refreshLive() }
                    }
                    HStack {
                        Text("Last checked: \(permissions.lastRefreshedAt.formatted(date: .omitted, time: .standard))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(permissions.isRefreshing ? "Checking..." : "Refresh Status") {
                            Task { await permissions.refreshLive() }
                        }
                        .disabled(permissions.isRefreshing)
                    }
                }
                .padding(8)
            }
        }
    }

    private func permissionRow(_ label: String, granted: Bool, pane: SystemSettingsPane, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? .green : .orange)
            Text(label)
            Spacer()
            if !granted {
                Button("Open Settings") {
                    permissions.openSystemSettings(pane)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Grant", action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else {
                Text("Granted").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var activeStyleBinding: Binding<ScreenStyle> {
        Binding(
            get: {
                if store.state.settings.individualStylingPerScreen, !viewModel.selectedScreenID.isEmpty {
                    return store.state.screenStyles[viewModel.selectedScreenID] ?? store.state.sharedStyle
                }
                return store.state.sharedStyle
            },
            set: { newValue in
                if store.state.settings.individualStylingPerScreen, !viewModel.selectedScreenID.isEmpty {
                    store.state.screenStyles[viewModel.selectedScreenID] = newValue
                } else {
                    store.state.sharedStyle = newValue
                }
            }
        )
    }

    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Style & Themes").font(.title2.bold())

            if store.state.settings.individualStylingPerScreen {
                Picker("Screen", selection: $viewModel.selectedScreenID) {
                    ForEach(NSScreen.screens, id: \.displayIDString) { screen in
                        Text("\(screen.localizedName) (\(screen.relativePositionLabel))").tag(screen.displayIDString)
                    }
                }
            }

            GroupBox("Theme Presets") {
                HStack(spacing: 8) {
                    ForEach(ThemePreset.allCases, id: \.self) { preset in
                        Button(preset.rawValue) {
                            store.applyTheme(preset, screenID: store.state.settings.individualStylingPerScreen ? viewModel.selectedScreenID : nil)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(8)
            }

            GroupBox("Layout & Sizing") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Position", selection: activeStyleBinding.screenPosition) {
                        ForEach(ScreenPosition.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Application Style", selection: activeStyleBinding.applicationDisplayStyle) {
                        Text("macOS Icons").tag(ApplicationDisplayStyle.macOS)
                        Text("Ungrouped Labeled").tag(ApplicationDisplayStyle.ungroupedLabeled)
                        Text("Hybrid").tag(ApplicationDisplayStyle.hybrid)
                    }
                    Picker("Width Mode", selection: activeStyleBinding.barWidthMode) {
                        ForEach(BarWidthMode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Picker("Auto-Hide", selection: activeStyleBinding.autoHideMode) {
                        Text("Always Visible").tag(AutoHideMode.disabled)
                        Text("Auto-Hide Like Dock (Lower & Rise)").tag(AutoHideMode.always)
                        Text("Hide When Windows Overlap").tag(AutoHideMode.overlap)
                    }
                    if activeStyleBinding.autoHideMode.wrappedValue != .disabled {
                        Picker("Hide Animation", selection: activeStyleBinding.animationAutoHide) {
                            ForEach(AutoHideAnimation.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        HStack {
                            Text("Slide Duration: \(String(format: "%.2fs", activeStyleBinding.animationAutoHideDuration.wrappedValue))")
                            Slider(value: activeStyleBinding.animationAutoHideDuration, in: 0.08...0.5, step: 0.02)
                        }
                        HStack {
                            Text("Rise Delay: \(String(format: "%.2fs", store.state.settings.autoHideShowDelay))")
                            Slider(value: $store.state.settings.autoHideShowDelay, in: 0.0...0.6, step: 0.02)
                        }
                        HStack {
                            Text("Lower Delay: \(String(format: "%.2fs", store.state.settings.autoHideHideDelay))")
                            Slider(value: $store.state.settings.autoHideHideDelay, in: 0.1...1.5, step: 0.05)
                        }
                        HStack {
                            Text("Peek When Lowered: \(Int(activeStyleBinding.autoHidePeekVisiblePercentage.wrappedValue))%")
                            Slider(value: activeStyleBinding.autoHidePeekVisiblePercentage, in: 0...25, step: 1)
                        }
                        Toggle("Only trigger rise over bar width", isOn: activeStyleBinding.limitAutoHideActivationAreaToBar)
                    }
                    HStack {
                        Text("Icon Size: \(Int(activeStyleBinding.iconSize.wrappedValue)) pt")
                        Slider(value: activeStyleBinding.iconSize, in: 24...80)
                    }
                    HStack {
                        Text("Corner Radius: \(Int(activeStyleBinding.cornerRadiusTop.wrappedValue)) pt")
                        Slider(value: activeStyleBinding.cornerRadiusTop, in: 0...32)
                    }
                }
                .padding(8)
            }

            GroupBox("Built-In Widgets") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180))], alignment: .leading, spacing: 8) {
                    Toggle("Start Menu button", isOn: activeStyleBinding.showLogo)
                    Toggle("Date & Time", isOn: activeStyleBinding.showDateAndTime)
                    Toggle("24-hour clock", isOn: activeStyleBinding.use24hTimeFormat)
                    Toggle("Battery", isOn: activeStyleBinding.showBattery)
                    Toggle("Weather", isOn: activeStyleBinding.showWeather)
                    Toggle("Volume & Controls", isOn: activeStyleBinding.showVolumeControl)
                    Toggle("Trash", isOn: activeStyleBinding.showTrashFolder)
                    Toggle("Collapse toggle", isOn: activeStyleBinding.showCollapseToggle)
                    Toggle("Window Switcher button", isOn: activeStyleBinding.showWindowSwitcherButton)
                    Toggle("Clear View strip", isOn: activeStyleBinding.enableClearView)
                }
                .padding(8)
            }

            GroupBox("Weather & Dreadcast CLI") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Provider", selection: activeStyleBinding.weatherProvider) {
                            Text("Auto (Dreadcast + fallback)").tag(WeatherProviderPreference.auto)
                            Text("Dreadcast CLI").tag(WeatherProviderPreference.dreadcast)
                            Text("Open-Meteo").tag(WeatherProviderPreference.openMeteo)
                        }
                        if WeatherService.shared.isDreadcastInstalled {
                            Button("Open Dreadcast") {
                                WeatherService.shared.openDreadcastApp()
                            }
                        }
                    }
                    HStack {
                        TextField("Manual city (leave blank for current / Dreadcast)", text: activeStyleBinding.weatherManualLocation)
                            .textFieldStyle(.roundedBorder)
                        Toggle("°F", isOn: activeStyleBinding.weatherUseFahrenheit)
                        Button("Refresh") {
                            WeatherService.shared.refresh(
                                manualCity: activeStyleBinding.weatherManualLocation.wrappedValue,
                                provider: activeStyleBinding.weatherProvider.wrappedValue
                            )
                        }
                    }
                    if let note = WeatherService.shared.dreadcastStatusNote {
                        Text("Dreadcast: \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
            }

            GroupBox("Widget Stack") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Compact stack icon mode", isOn: activeStyleBinding.widgetStackIconMode)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], alignment: .leading, spacing: 6) {
                        ForEach(WidgetKind.allCases.filter(\.isWidgetStackEligible), id: \.self) { wk in
                            Toggle(wk.rawValue.capitalized, isOn: Binding(
                                get: { activeStyleBinding.widgetStackWidgets.wrappedValue.contains(wk) },
                                set: { enabled in
                                    var list = activeStyleBinding.widgetStackWidgets.wrappedValue
                                    if enabled {
                                        if !list.contains(wk) { list.append(wk) }
                                    } else {
                                        list.removeAll { $0 == wk }
                                    }
                                    activeStyleBinding.widgetStackWidgets.wrappedValue = list
                                }
                            ))
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var applicationsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Applications & Previews").font(.title2.bold())
            GroupBox("Switching & Visibility") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Click Behavior", selection: $store.state.settings.applicationSwitchingMode) {
                        Text("macOS (all windows)").tag(ApplicationSwitchingMode.macOS)
                        Text("GNOME (last active window)").tag(ApplicationSwitchingMode.gnome)
                        Text("Windows (show preview if >1)").tag(ApplicationSwitchingMode.windows)
                    }
                    Picker("Second Click", selection: $store.state.settings.secondClickAction) {
                        Text("None").tag(SecondClickAction.none)
                        Text("Hide").tag(SecondClickAction.hide)
                        Text("Minimize").tag(SecondClickAction.minimize)
                    }
                    Picker("Sort Mode", selection: $store.state.settings.sortingMode) {
                        ForEach(SortMode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    Toggle("Show apps only on active screen", isOn: $store.state.settings.onlyOnActiveScreen)
                    Toggle("Only show pinned applications (launcher mode)", isOn: $store.state.settings.onlyShowPinnedApplications)
                    Toggle("Show running apps without windows", isOn: $store.state.settings.showApplicationsWithNoWindows)
                    Toggle("Hide running apps grouped in Stacks from main bar", isOn: $store.state.settings.hideGroupedRunningAppsFromMainBar)
                    Toggle("Show live window previews on hover", isOn: $store.state.settings.showPreviews)
                    Toggle("Show preview window close/minimize/zoom buttons", isOn: $store.state.settings.showPreviewWindowActions)
                }
                .padding(8)
            }
        }
    }

    private var windowSnapSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Window Layouts & Snapping").font(.title2.bold())
            GroupBox("Snapping Options") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Enable window snapping", isOn: $store.state.settings.windowSnapEnabled)
                    Toggle("Quadrant (corner) snapping", isOn: $store.state.settings.windowSnapQuadrantSnappingEnabled)
                    Toggle("Show snap layouts while dragging", isOn: $store.state.settings.windowSnapShowLayoutsWhileDragging)
                    Toggle("Double-click title bar to maximize/restore", isOn: $store.state.settings.windowSnapTitleBarDoubleClickMaximize)
                    Toggle("Enable Window Switcher", isOn: $store.state.settings.windowSwitcherEnabled)
                }
                .padding(8)
            }
            GroupBox("Quick Snap Actions (Active Window)") {
                HStack(spacing: 8) {
                    Button("Left Half") { WindowSnapService.shared.snapFrontmostWindow(to: .leftHalf) }
                    Button("Right Half") { WindowSnapService.shared.snapFrontmostWindow(to: .rightHalf) }
                    Button("Maximize") { WindowSnapService.shared.snapFrontmostWindow(to: .maximize) }
                    Button("Restore") { WindowSnapService.shared.restoreFrontmostWindow() }
                }
                .padding(8)
            }
        }
    }

    private var workspacesAndBackupsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Workspaces & Configuration Backups").font(.title2.bold())

            GroupBox("Workspaces") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("New workspace name", text: $viewModel.newWorkspaceName)
                            .textFieldStyle(.roundedBorder)
                        Button("Create") {
                            let name = viewModel.newWorkspaceName.trimmingCharacters(in: .whitespaces)
                            guard !name.isEmpty else { return }
                            let ws = store.createWorkspace(name: name)
                            store.activateWorkspace(id: ws.id)
                            viewModel.newWorkspaceName = ""
                        }
                    }
                    ForEach(store.state.workspaces) { ws in
                        HStack {
                            Image(systemName: ws.id == store.state.activeWorkspaceID ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(ws.id == store.state.activeWorkspaceID ? .green : .secondary)
                            Text(ws.name)
                            Text("(\(ws.elements.count) items)").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if ws.id != store.state.activeWorkspaceID {
                                Button("Activate") { store.activateWorkspace(id: ws.id) }
                                Button("Delete") { store.deleteWorkspace(id: ws.id) }
                            }
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("Configuration Backups") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Create Backup") {
                            if let (_, createdNew) = try? store.createBackup(origin: .manual) {
                                viewModel.backupStatusMessage = createdNew ? "Backup created." : "Identical backup already exists."
                            }
                        }
                        Button("Import Backup File...") {
                            let panel = NSOpenPanel()
                            if panel.runModal() == .OK, let url = panel.url,
                               let imported = try? store.dataStore.importBackup(from: url) {
                                try? store.restoreBackup(imported)
                                viewModel.backupStatusMessage = "Imported & restored backup."
                            }
                        }
                    }
                    ForEach(store.backups.prefix(8)) { b in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(b.origin.rawValue) — \(b.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption.weight(.medium))
                                if let note = b.note {
                                    Text(note).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Restore") { try? store.restoreBackup(b) }
                            Button("Delete") { try? store.deleteBackup(id: b.id) }
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Keyboard Shortcuts").font(.title2.bold())
            GroupBox("Global Hotkeys (e.g. cmd+shift+k, ctrl+option+left)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.shortcuts) { binding in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(binding.title).font(.body)
                                Text(binding.group).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            TextField("None", text: Binding(
                                get: { binding.keyCombo ?? "" },
                                set: { store.setShortcut(id: binding.id, keyCombo: $0.isEmpty ? nil : $0) }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private var upstreamUpdatesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Updates & Upstream Sync").font(.title2.bold())

            GroupBox("SidebarLocal Self-Update (GitHub Releases)") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(
                        "Automatically download, install & relaunch updates (loops every 5 min)",
                        isOn: $store.state.settings.autoInstallAppUpdates
                    )
                    Text(githubUpdater.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button(githubUpdater.isChecking ? "Checking..." : "Check Now") {
                            Task {
                                await githubUpdater.checkForUpdates(autoInstall: store.state.settings.autoInstallAppUpdates)
                            }
                        }
                        .disabled(githubUpdater.isChecking || githubUpdater.isInstalling)

                        if githubUpdater.updateAvailable {
                            Button("Install & Relaunch") {
                                Task { await githubUpdater.installUpdate() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding(8)
            }

            GroupBox("Appcast Feed & Baseline") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tracked Baseline: Sidebar \(upstreamService.baselineVersion)")
                        .font(.headline)
                    Text("Feed: \(UpstreamUpdateService.defaultAppcastURL.absoluteString)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Toggle(
                        "Automatically download & run headless Ghidra decompilation on new upstream releases",
                        isOn: $store.state.settings.autoSyncUpstreamUpdates
                    )
                    Text(upstreamService.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button(upstreamService.isChecking ? "Checking..." : "Check Upstream Appcast") {
                            Task {
                                await upstreamService.checkAndAutoSyncIfNeeded(
                                    autoSyncEnabled: store.state.settings.autoSyncUpstreamUpdates
                                )
                            }
                        }
                        .disabled(upstreamService.isChecking || upstreamService.isSyncing)

                        if let latest = upstreamService.latestRelease {
                            Button(upstreamService.isSyncing ? "Decompiling..." : "Download & Ghidra Decompile \(latest.shortVersion)") {
                                Task { await upstreamService.stageAndAnalyzeUpdate(latest, runGhidra: true) }
                            }
                            .disabled(upstreamService.isSyncing)
                        }

                        if let deltaURL = upstreamService.latestDeltaURL {
                            Button("Open Delta Report") {
                                NSWorkspace.shared.open(deltaURL)
                            }
                        }
                    }
                }
                .padding(8)
            }

            if let manifest = upstreamService.latestManifest {
                GroupBox("Last Ghidra Sync (\(manifest.targetVersion))") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Changed binaries: \(manifest.changedBinaries.isEmpty ? "None" : manifest.changedBinaries.joined(separator: ", "))")
                            .font(.caption)
                        Text("Decompiled with Ghidra: \(manifest.decompiledBinaries.isEmpty ? "None" : manifest.decompiledBinaries.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                }
            }

            if !upstreamService.releases.isEmpty {
                GroupBox("Published Upstream Releases") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(upstreamService.releases.prefix(5)) { rel in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Sidebar \(rel.shortVersion) (build \(rel.version))")
                                        .font(.caption.weight(.semibold))
                                    Text(rel.pubDate)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Decompile & Diff") {
                                    Task { await upstreamService.stageAndAnalyzeUpdate(rel, runGhidra: true) }
                                }
                                .controlSize(.small)
                                .disabled(upstreamService.isSyncing)
                            }
                        }
                    }
                    .padding(8)
                }
            }

            if let md = upstreamService.latestDeltaMarkdown {
                GroupBox("Latest Delta Report") {
                    ScrollView {
                        Text(md)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 180)
                    .padding(6)
                }
            }
        }
    }

    private var expertSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Expert & AI Assistants (MCP)").font(.title2.bold())
            GroupBox("Scripting & MCP Server") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Allow AI assistants and scripts (MCP)", isOn: $store.state.settings.allowScripting)
                    Toggle("Allow scripted changes", isOn: $store.state.settings.allowScriptingChanges)
                        .disabled(!store.state.settings.allowScripting)
                    Text("Local HTTP MCP endpoint: http://127.0.0.1:\(mcpServer.activePort)/mcp/\(mcpServer.secretToken)")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            GroupBox("Recent Scripted Changes") {
                VStack(alignment: .leading, spacing: 6) {
                    if store.changeJournal.isEmpty {
                        Text("No scripted changes recorded.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(store.changeJournal.prefix(10)) { rec in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(rec.summary).font(.caption.weight(.medium))
                                    Text(rec.timestamp.formatted(date: .omitted, time: .shortened))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Undo") { _ = store.undoScriptChange(id: rec.id) }
                                    .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(8)
            }
        }
    }
}
