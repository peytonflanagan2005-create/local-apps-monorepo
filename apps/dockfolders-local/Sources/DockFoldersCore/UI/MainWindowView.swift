import AppKit
import SwiftUI
import UniformTypeIdentifiers

public final class MainWindowViewModel: ObservableObject {
    @Published public var selectedFolderID: UUID?
    @Published public var showInstantsSheet = false
    @Published public var showGlobalSettings = false
    @Published public var statusMessage: String?
    @Published public var hasAccessibility = DockObserver.hasAccessibilityPermission()
    @Published public var instantSets: [InstantSet] = []

    public init() {}
}

public struct MainWindowView: View {
    @ObservedObject var folderStore: FolderStore
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var updaterService: GitHubUpdaterService
    @ObservedObject var viewModel: MainWindowViewModel
    let placeholderBuilder: PlaceholderAppBuilder
    let panelManager: PanelManager

    public init(
        folderStore: FolderStore,
        settingsManager: SettingsManager,
        updaterService: GitHubUpdaterService = GitHubUpdaterService(),
        viewModel: MainWindowViewModel = MainWindowViewModel(),
        placeholderBuilder: PlaceholderAppBuilder,
        panelManager: PanelManager
    ) {
        self.folderStore = folderStore
        self.settingsManager = settingsManager
        self.updaterService = updaterService
        self.viewModel = viewModel
        self.placeholderBuilder = placeholderBuilder
        self.panelManager = panelManager
    }

    public var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                if !viewModel.hasAccessibility {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Accessibility Permission Needed")
                            .font(.caption.bold())
                        Text("Required to detect clicks & hovers on Dock icons.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("Open Accessibility Settings") {
                                DockObserver.openAccessibilitySettings()
                            }
                            .controlSize(.small)

                            Button("Re-check") {
                                viewModel.hasAccessibility = DockObserver.hasAccessibilityPermission()
                                if viewModel.hasAccessibility {
                                    panelManager.start()
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.15))
                }

                List(selection: $viewModel.selectedFolderID) {
                    Section("Folders") {
                        ForEach(folderStore.folders) { folder in
                            HStack(spacing: 8) {
                                Image(nsImage: FolderIconRenderer.renderFolderIcon(for: folder, canvasSize: 48))
                                    .resizable()
                                    .frame(width: 24, height: 24)
                                VStack(alignment: .leading) {
                                    Text(folder.name)
                                        .lineLimit(1)
                                    Text("\(folder.apps.count) items")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(folder.id)
                        }
                    }
                }

                Divider()
                HStack {
                    Button {
                        let created = folderStore.createFolder(name: "New Folder")
                        viewModel.selectedFolderID = created.id
                    } label: {
                        Label("New", systemImage: "plus")
                    }
                    Spacer()
                    Button {
                        viewModel.instantSets = InstantScanner.scanInstalledInstants()
                        viewModel.showInstantsSheet = true
                    } label: {
                        Label("Instants", systemImage: "sparkles")
                    }
                    Button {
                        viewModel.showGlobalSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                .padding(8)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            if let id = viewModel.selectedFolderID,
               let index = folderStore.folders.firstIndex(where: { $0.id == id }) {
                FolderDetailView(
                    folder: Binding(
                        get: { folderStore.folders[index] },
                        set: { folderStore.updateFolder($0) }
                    ),
                    placeholderBuilder: placeholderBuilder,
                    panelManager: panelManager,
                    onDeleteFolder: {
                        let toDelete = folderStore.folders[index]
                        placeholderBuilder.deletePlaceholder(for: toDelete)
                        folderStore.deleteFolder(id: toDelete.id)
                        viewModel.selectedFolderID = folderStore.folders.first?.id
                    },
                    statusMessage: $viewModel.statusMessage
                )
            } else {
                ContentUnavailableView(
                    "Select or Create a Dock Folder",
                    systemImage: "folder.badge.plus",
                    description: Text("Group apps and files into a folder, build its placeholder, and drag it to your Dock.")
                )
            }
        }
        .onAppear {
            if viewModel.selectedFolderID == nil {
                viewModel.selectedFolderID = folderStore.folders.first?.id
            }
            refreshAccessibility()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAccessibility()
        }
        .sheet(isPresented: $viewModel.showInstantsSheet) {
            InstantsSheetView(
                sets: viewModel.instantSets,
                onSelect: { instant in
                    let created = folderStore.createFolder(name: instant.title, apps: instant.items)
                    viewModel.selectedFolderID = created.id
                    viewModel.showInstantsSheet = false
                },
                onClose: {
                    viewModel.showInstantsSheet = false
                }
            )
        }
        .sheet(isPresented: $viewModel.showGlobalSettings) {
            GlobalSettingsSheetView(
                settingsManager: settingsManager,
                updaterService: updaterService,
                onClose: {
                    viewModel.showGlobalSettings = false
                }
            )
        }
        .frame(minWidth: 780, minHeight: 520)
    }

    private func refreshAccessibility() {
        let trusted = DockObserver.hasAccessibilityPermission()
        viewModel.hasAccessibility = trusted
        if trusted {
            panelManager.start()
        }
    }
}

private struct FolderDetailView: View {
    @Binding var folder: DockFolder
    let placeholderBuilder: PlaceholderAppBuilder
    let panelManager: PanelManager
    let onDeleteFolder: () -> Void
    @Binding var statusMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    Image(nsImage: FolderIconRenderer.renderFolderIcon(for: folder, canvasSize: 128))
                        .resizable()
                        .frame(width: 64, height: 64)

                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Folder Name", text: $folder.name)
                            .textFieldStyle(.roundedBorder)
                            .font(.title3.bold())

                        HStack(spacing: 8) {
                            Button("Build & Update Placeholder") {
                                buildPlaceholder()
                            }
                            .buttonStyle(.borderedProminent)

                            if let path = folder.placeholderAppPath {
                                Button("Reveal in Finder (Drag to Dock)") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                }
                            }

                            Button("Preview Popup") {
                                panelManager.expand(folder: folder)
                            }
                        }
                    }

                    Spacer()

                    Button(role: .destructive, action: onDeleteFolder) {
                        Image(systemName: "trash")
                    }
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack {
                    Text("Items (\(folder.apps.count))")
                        .font(.headline)
                    Spacer()
                    Button("Add Apps or Files...") {
                        pickFiles()
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 12)], spacing: 12) {
                    ForEach(folder.apps) { item in
                        VStack(spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                Image(nsImage: FolderIconRenderer.resolveItemIcon(for: item, size: 48))
                                    .resizable()
                                    .frame(width: 48, height: 48)
                                    .padding(4)

                                Button {
                                    PoofAnimator.playFeedback()
                                    folder.apps.removeAll { $0.id == item.id }
                                    folder.iconVersion += 1
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            Text(item.displayName)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .padding(6)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(10)
                .frame(minHeight: 110)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    handleDrop(providers: providers)
                }

                Divider()

                Text("Appearance & Behavior")
                    .font(.headline)

                Form {
                    Picker("Dock Icon Mode", selection: $folder.settings.iconMode) {
                        Text("Dynamic Grid").tag(IconMode.dynamic)
                        Text("Stack").tag(IconMode.stack)
                        Text("Static Icon").tag(IconMode.staticIcon)
                    }
                    if folder.settings.iconMode == .dynamic {
                        Picker("Grid Density", selection: $folder.settings.iconGrid) {
                            Text("2 x 2").tag(IconGridPreset.grid2x2)
                            Text("3 x 3").tag(IconGridPreset.grid3x3)
                        }
                    } else if folder.settings.iconMode == .staticIcon {
                        HStack {
                            Button("Choose Custom Icon...") {
                                pickStaticIcon()
                            }
                            if folder.settings.staticIconData != nil {
                                Button("Clear") {
                                    folder.settings.staticIconData = nil
                                    folder.iconVersion += 1
                                }
                            }
                        }
                    }
                    Picker("Popup Layout", selection: $folder.settings.expandedLayoutStyle) {
                        Text("Grid").tag(ExpandedLayoutStyle.grid)
                        Text("List").tag(ExpandedLayoutStyle.list)
                    }
                    Picker("Sort Order", selection: $folder.settings.contentsSortOrder) {
                        Text("Custom").tag(ContentsSortOrder.custom)
                        Text("Name").tag(ContentsSortOrder.nameAscending)
                        Text("Kind").tag(ContentsSortOrder.kind)
                        Text("Date Added").tag(ContentsSortOrder.dateAddedDescending)
                    }
                    Toggle("Icon Tint", isOn: $folder.settings.iconTintEnabled)
                    if folder.settings.iconTintEnabled {
                        ColorPicker("Icon Tint Color", selection: Binding(
                            get: { Color(nsColor: folder.settings.iconTintColor.nsColor) },
                            set: { folder.settings.iconTintColor = CodableColor(nsColor: NSColor($0)) }
                        ))
                    }
                    Toggle("Popup Tint", isOn: $folder.settings.expandedTintEnabled)
                    if folder.settings.expandedTintEnabled {
                        ColorPicker("Popup Tint Color", selection: Binding(
                            get: { Color(nsColor: folder.settings.expandedTintColor.nsColor) },
                            set: { folder.settings.expandedTintColor = CodableColor(nsColor: NSColor($0)) }
                        ))
                    }
                    Toggle("Sync Icon & Popup Colors", isOn: $folder.settings.syncColor)
                    Toggle("Enable Global Hotkey (⌘⇧1–9)", isOn: $folder.settings.keyboardShortcutEnabled)
                    Toggle("Enable Pinned App", isOn: $folder.settings.pinnedAppEnabled)
                    if folder.settings.pinnedAppEnabled {
                        Picker("Pinned App", selection: Binding(
                            get: { folder.settings.pinnedAppBundleID ?? "" },
                            set: { folder.settings.pinnedAppBundleID = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("First Item").tag("")
                            ForEach(folder.apps.filter { $0.bundleIdentifier != nil }) { item in
                                Text(item.displayName).tag(item.bundleIdentifier ?? "")
                            }
                        }
                    }
                    Toggle("Use Global Gesture Settings", isOn: $folder.settings.useGlobalGestures)
                    if !folder.settings.useGlobalGestures {
                        folderGesturePicker("Left Click", trigger: .leftClick)
                        folderGesturePicker("Right Click", trigger: .rightClick)
                        folderGesturePicker("Hover", trigger: .hover)
                        folderGesturePicker("Scroll Up", trigger: .scrollUp)
                        folderGesturePicker("Scroll Down", trigger: .scrollDown)
                    }
                }
                .formStyle(.grouped)
            }
            .padding(20)
        }
    }

    private func folderGesturePicker(_ label: String, trigger: GestureTrigger) -> some View {
        Picker(label, selection: Binding(
            get: { (folder.settings.gestureOverrides ?? GestureMap()).action(for: trigger) },
            set: { newAction in
                var map = folder.settings.gestureOverrides ?? GestureMap()
                map.bindings[trigger] = newAction
                folder.settings.gestureOverrides = map
            }
        )) {
            Text("Toggle Folder").tag(GestureAction.toggle)
            Text("Expand Folder").tag(GestureAction.expand)
            Text("Collapse Folder").tag(GestureAction.collapse)
            Text("Open Pinned App").tag(GestureAction.openPinnedApp)
            Text("Reveal in Finder").tag(GestureAction.openInFinder)
            Text("Nothing").tag(GestureAction.nothing)
        }
    }

    private func pickStaticIcon() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .icns]
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            folder.settings.staticIconData = data
            folder.iconVersion += 1
        }
    }

    private func buildPlaceholder() {
        do {
            let appURL = try placeholderBuilder.buildOrUpdatePlaceholder(for: folder)
            folder.placeholderAppPath = appURL.path
            folder.iconVersion += 1
            statusMessage = "Placeholder updated at \(appURL.lastPathComponent). Drag it from Finder to your Dock."
        } catch {
            statusMessage = "Failed to build placeholder: \(error.localizedDescription)"
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK {
            for url in panel.urls {
                addFileURL(url)
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil) else { return }
                DispatchQueue.main.async {
                    addFileURL(url)
                }
            }
        }
        return true
    }

    private func addFileURL(_ url: URL) {
        let isApp = url.pathExtension.lowercased() == "app"
        let bundle = isApp ? Bundle(url: url) : nil
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let item = FolderItem(
            bundleIdentifier: bundle?.bundleIdentifier,
            displayName: name,
            appPath: url.path,
            isApplication: isApp
        )
        if !folder.apps.contains(where: { $0.appPath == item.appPath }) {
            folder.apps.append(item)
            folder.iconVersion += 1
        }
    }
}

private struct InstantsSheetView: View {
    let sets: [InstantSet]
    let onSelect: (InstantSet) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Instants")
                    .font(.title2.bold())
                Spacer()
                Button("Close", action: onClose)
            }
            List(sets) { set in
                HStack {
                    VStack(alignment: .leading) {
                        Text(set.title).font(.headline)
                        Text(set.categoryDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Add Folder") {
                        onSelect(set)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 420, height: 380)
    }
}

private struct GlobalSettingsSheetView: View {
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var updaterService: GitHubUpdaterService
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Global Settings")
                    .font(.title2.bold())
                Spacer()
                Button("Done", action: onClose)
            }
            Form {
                Toggle("Hide Menu Bar Icon", isOn: $settingsManager.hideMenuBarIcon)
                Picker("Default Popup Layout", selection: $settingsManager.expandedFolderStyle) {
                    Text("Grid").tag(ExpandedLayoutStyle.grid)
                    Text("List").tag(ExpandedLayoutStyle.list)
                }
                Section("Dock Gestures") {
                    gesturePicker("Left Click", trigger: .leftClick)
                    gesturePicker("Right Click", trigger: .rightClick)
                    gesturePicker("Hover", trigger: .hover)
                    gesturePicker("Scroll Up", trigger: .scrollUp)
                    gesturePicker("Scroll Down", trigger: .scrollDown)
                }
                Section("GitHub Updates") {
                    HStack {
                        Text(updaterService.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Check for Updates") {
                            updaterService.checkForUpdates()
                        }
                        .disabled(updaterService.isChecking)
                        if updaterService.updateAvailable {
                            Button("Install & Relaunch") {
                                updaterService.installOrOpenUpdate()
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(16)
        .frame(width: 460, height: 480)
    }

    private func gesturePicker(_ label: String, trigger: GestureTrigger) -> some View {
        Picker(label, selection: Binding(
            get: { settingsManager.gestureMap.action(for: trigger) },
            set: { settingsManager.gestureMap.bindings[trigger] = $0 }
        )) {
            Text("Toggle Folder").tag(GestureAction.toggle)
            Text("Expand Folder").tag(GestureAction.expand)
            Text("Collapse Folder").tag(GestureAction.collapse)
            Text("Open Pinned App").tag(GestureAction.openPinnedApp)
            Text("Reveal in Finder").tag(GestureAction.openInFinder)
            Text("Nothing").tag(GestureAction.nothing)
        }
    }
}
