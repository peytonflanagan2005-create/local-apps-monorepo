import AppKit
import Foundation

/// Central observable store for SidebarLocal state, workspaces, items, styles, shortcuts, backups, and undo journal.
@MainActor
public final class SidebarStore: ObservableObject {
    public let dataStore: DataStore

    @Published public var state: SidebarState
    @Published public var shortcuts: [ShortcutBinding]
    @Published public var changeJournal: [SettingsChangeRecord]
    @Published public var backups: [ConfigurationBackup]
    @Published public var isCustomizerMode: Bool = false

    private var didCreateScriptingBackupInSession = false

    public init(dataStore: DataStore = DataStore()) {
        self.dataStore = dataStore
        self.state = dataStore.loadState()
        self.shortcuts = dataStore.loadShortcuts()
        self.changeJournal = dataStore.loadChanges()
        self.backups = dataStore.listBackups()
    }

    public func persistState() {
        dataStore.saveStateAsync(state)
    }

    // MARK: - Item & Area Management

    public func addElement(_ element: SidebarElement) {
        var ws = state.activeWorkspace
        ws.elements.append(element)
        state.activeWorkspace = ws
        persistState()
    }

    public func pinApplication(name: String, bundleID: String?, path: String?, area: BarArea = .default, screenIDs: [String] = ["all"]) {
        var ws = state.activeWorkspace
        if let idx = ws.elements.firstIndex(where: {
            $0.kind == .application && ($0.bundleIdentifier == bundleID && bundleID != nil || $0.path == path && path != nil)
        }) {
            ws.elements[idx].pinnedScreens = screenIDs
            ws.elements[idx].appOptions.hidden = false
            ws.elements[idx].area = area
        } else {
            let item = SidebarElement(
                kind: .application,
                title: name,
                bundleIdentifier: bundleID,
                path: path,
                area: area,
                pinnedScreens: screenIDs
            )
            ws.elements.append(item)
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func unpinElement(id: UUID, screenID: String? = nil) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == id }) else { return }
        if let screenID, ws.elements[idx].pinnedScreens.contains("all") == false {
            ws.elements[idx].pinnedScreens.removeAll { $0 == screenID }
            if ws.elements[idx].pinnedScreens.isEmpty {
                ws.elements.remove(at: idx)
            }
        } else {
            ws.elements.remove(at: idx)
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func removeElement(id: UUID) {
        var ws = state.activeWorkspace
        ws.elements.removeAll { $0.id == id }
        for idx in ws.elements.indices {
            ws.elements[idx].stackChildIDs.removeAll { $0 == id }
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func setElementHidden(id: UUID, hidden: Bool) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == id }) else { return }
        ws.elements[idx].appOptions.hidden = hidden
        state.activeWorkspace = ws
        persistState()
    }

    public func setElementArea(id: UUID, area: BarArea, screenID: String? = nil) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == id }) else { return }
        if let screenID {
            ws.elements[idx].areaByScreen[screenID] = area
        } else {
            ws.elements[idx].area = area
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func moveElement(id: UUID, by offset: Int) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == id }) else { return }
        let area = ws.elements[idx].area
        let sameAreaIndices = ws.elements.indices.filter { ws.elements[$0].area == area }
        guard let pos = sameAreaIndices.firstIndex(of: idx) else { return }
        let targetPos = max(0, min(sameAreaIndices.count - 1, pos + offset))
        guard targetPos != pos else { return }
        let targetIndex = sameAreaIndices[targetPos]
        let el = ws.elements.remove(at: idx)
        let insertIndex = idx < targetIndex ? targetIndex : targetIndex
        ws.elements.insert(el, at: insertIndex)
        if state.settings.sortingMode == .alphabetical {
            state.settings.sortingMode = .default
        }
        state.activeWorkspace = ws
        persistState()
    }

    /// Reorders any bar item (pinned element OR unpinned running app) relative to any target item or area.
    @discardableResult
    public func reorderForDrag(
        draggedElementID: UUID?,
        draggedApp: (title: String, bundleID: String?, path: String?)?,
        targetElementID: UUID?,
        targetApp: (title: String, bundleID: String?, path: String?)?,
        targetArea: BarArea,
        screenID: String? = nil
    ) -> UUID? {
        let sourceID: UUID
        if let draggedElementID {
            sourceID = draggedElementID
        } else if let app = draggedApp {
            sourceID = pinOrEnsureElement(title: app.title, bundleID: app.bundleID, path: app.path, area: targetArea)
        } else {
            return nil
        }

        let resolvedTargetID: UUID?
        if let targetElementID {
            resolvedTargetID = targetElementID
        } else if let app = targetApp {
            resolvedTargetID = pinOrEnsureElement(title: app.title, bundleID: app.bundleID, path: app.path, area: targetArea)
        } else {
            resolvedTargetID = nil
        }

        moveElement(id: sourceID, relativeTo: resolvedTargetID, targetArea: targetArea, screenID: screenID)
        return sourceID
    }

    private func pinOrEnsureElement(title: String, bundleID: String?, path: String?, area: BarArea) -> UUID {
        var ws = state.activeWorkspace
        if let existing = ws.elements.first(where: {
            $0.kind == .application && (
                (bundleID != nil && $0.bundleIdentifier == bundleID)
                || (path != nil && $0.path == path)
            )
        }) {
            return existing.id
        }
        let created = SidebarElement(
            kind: .application,
            title: title,
            bundleIdentifier: bundleID,
            path: path,
            area: area,
            pinnedScreens: ["all"]
        )
        ws.elements.append(created)
        state.activeWorkspace = ws
        return created.id
    }

    /// Moves a persisted element before/after `targetID` inside `targetArea`, disabling alphabetical auto-sort so manual order sticks.
    public func moveElement(
        id sourceID: UUID,
        relativeTo targetID: UUID?,
        targetArea: BarArea,
        screenID: String? = nil
    ) {
        guard sourceID != targetID else { return }
        var ws = state.activeWorkspace
        guard let oldIndex = ws.elements.firstIndex(where: { $0.id == sourceID }) else { return }
        let oldTargetIndex = targetID.flatMap { tid in ws.elements.firstIndex(where: { $0.id == tid }) }

        var el = ws.elements.remove(at: oldIndex)
        el.area = targetArea
        if let screenID {
            el.areaByScreen[screenID] = targetArea
        }

        if let targetID, let newTargetIdx = ws.elements.firstIndex(where: { $0.id == targetID }) {
            let insertIdx = (oldTargetIndex != nil && oldIndex < oldTargetIndex!)
                ? min(ws.elements.count, newTargetIdx + 1)
                : newTargetIdx
            ws.elements.insert(el, at: insertIdx)
        } else {
            ws.elements.append(el)
        }

        if state.settings.sortingMode == .alphabetical {
            state.settings.sortingMode = .default
        }
        state.activeWorkspace = ws
        persistState()
    }

    /// Pins an unpinned running app if needed and places it at the requested drop target.
    @discardableResult
    public func pinOrMoveRunningApp(
        title: String,
        bundleID: String?,
        path: String?,
        relativeTo targetID: UUID?,
        targetArea: BarArea,
        screenID: String? = nil
    ) -> UUID {
        var ws = state.activeWorkspace
        let existingID = ws.elements.first(where: {
            $0.kind == .application && (
                (bundleID != nil && $0.bundleIdentifier == bundleID)
                || (path != nil && $0.path == path)
            )
        })?.id

        let elementID: UUID
        if let existingID {
            elementID = existingID
        } else {
            let created = SidebarElement(
                kind: .application,
                title: title,
                bundleIdentifier: bundleID,
                path: path,
                area: targetArea,
                pinnedScreens: ["all"]
            )
            ws.elements.append(created)
            state.activeWorkspace = ws
            elementID = created.id
        }
        moveElement(id: elementID, relativeTo: targetID, targetArea: targetArea, screenID: screenID)
        return elementID
    }

    public func moveElement(id: UUID, toEdge edge: String) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == id }) else { return }
        let el = ws.elements.remove(at: idx)
        if edge == "start" {
            ws.elements.insert(el, at: 0)
        } else {
            ws.elements.append(el)
        }
        state.activeWorkspace = ws
        persistState()
    }

    // MARK: - Stacks

    @discardableResult
    public func createStack(name: String, childIDs: [UUID], area: BarArea = .default) -> SidebarElement {
        var ws = state.activeWorkspace
        let stack = SidebarElement(
            kind: .stack,
            title: name.isEmpty ? "Stack" : name,
            area: area,
            pinnedScreens: ["all"],
            stackChildIDs: childIDs
        )
        ws.elements.append(stack)
        state.activeWorkspace = ws
        persistState()
        return stack
    }

    public func addToStack(itemID: UUID, stackID: UUID) {
        var ws = state.activeWorkspace
        guard let sIdx = ws.elements.firstIndex(where: { $0.id == stackID && $0.kind == .stack }) else { return }
        if !ws.elements[sIdx].stackChildIDs.contains(itemID) {
            ws.elements[sIdx].stackChildIDs.append(itemID)
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func removeFromStack(itemID: UUID, stackID: UUID) {
        var ws = state.activeWorkspace
        guard let sIdx = ws.elements.firstIndex(where: { $0.id == stackID && $0.kind == .stack }) else { return }
        ws.elements[sIdx].stackChildIDs.removeAll { $0 == itemID }
        state.activeWorkspace = ws
        persistState()
    }

    public func deleteStack(stackID: UUID) {
        var ws = state.activeWorkspace
        ws.elements.removeAll { $0.id == stackID && $0.kind == .stack }
        state.activeWorkspace = ws
        persistState()
    }

    public func addAppToStack(name: String, bundleID: String?, path: String?, stackID: UUID) {
        var ws = state.activeWorkspace
        guard let sIdx = ws.elements.firstIndex(where: { $0.id == stackID && $0.kind == .stack }) else { return }

        if let existingIdx = ws.elements.firstIndex(where: {
            $0.kind == .application && (($0.bundleIdentifier != nil && $0.bundleIdentifier == bundleID) || ($0.path != nil && $0.path == path))
        }) {
            let childID = ws.elements[existingIdx].id
            if !ws.elements[sIdx].stackChildIDs.contains(childID) {
                ws.elements[sIdx].stackChildIDs.append(childID)
            }
        } else {
            let child = SidebarElement(kind: .application, title: name, bundleIdentifier: bundleID, path: path)
            ws.elements.append(child)
            ws.elements[sIdx].stackChildIDs.append(child.id)
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func setStackViewStyle(stackID: UUID, style: StackViewStyle) {
        var ws = state.activeWorkspace
        guard let idx = ws.elements.firstIndex(where: { $0.id == stackID && $0.kind == .stack }) else { return }
        ws.elements[idx].stackOptions.stackView = style
        state.activeWorkspace = ws
        persistState()
    }

    /// Reconciles folders from `DockFoldersLocal` into `SidebarLocal` Stacks without duplicating synced items.
    @discardableResult
    public func importDockFoldersLocal(from url: URL = DockFoldersImportService.defaultFoldersURL) throws -> Int {
        guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
        let external = try DockFoldersImportService.shared.readFolders(from: url)
        let iconsDir = dataStore.baseDirectory.appendingPathComponent("custom-icons", isDirectory: true)
        var ws = state.activeWorkspace
        let updated = DockFoldersImportService.shared.reconcileFolders(
            external,
            into: ws.elements,
            iconsDirectory: iconsDir
        )
        if updated != ws.elements {
            ws.elements = updated
            state.activeWorkspace = ws
            persistState()
        }
        return external.count
    }

    // MARK: - Bar Collapse & Styles

    public func setCollapsed(_ collapsed: Bool, screenID: String? = nil) {
        var ws = state.activeWorkspace
        let targetIDs = screenID.map { [$0] } ?? NSScreen.screens.map(\.displayIDString)
        for sid in targetIDs {
            if collapsed {
                if !ws.collapsedScreenIDs.contains(sid) {
                    ws.collapsedScreenIDs.append(sid)
                }
            } else {
                ws.collapsedScreenIDs.removeAll { $0 == sid }
            }
        }
        state.activeWorkspace = ws
        persistState()
    }

    public func isCollapsed(screenID: String) -> Bool {
        state.activeWorkspace.collapsedScreenIDs.contains(screenID)
    }

    public func applyTheme(_ theme: ThemePreset, screenID: String? = nil) {
        let preset = ScreenStyle.preset(theme)
        if let screenID, state.settings.individualStylingPerScreen {
            state.screenStyles[screenID] = preset
        } else {
            state.sharedStyle = preset
            if !state.settings.individualStylingPerScreen {
                state.screenStyles.removeAll()
            }
        }
        persistState()
    }

    public func resetStyle(screenID: String? = nil) {
        applyTheme(.macOS, screenID: screenID)
    }

    public func copyStyle(from sourceScreenID: String, to targetScreenIDs: [String]) {
        let source = state.style(for: sourceScreenID)
        for tid in targetScreenIDs {
            state.screenStyles[tid] = source
        }
        persistState()
    }

    // MARK: - Workspaces

    @discardableResult
    public func createWorkspace(name: String, copyCurrentItems: Bool = true) -> Workspace {
        let elements = copyCurrentItems ? state.activeWorkspace.elements : []
        let ws = Workspace(name: name, elements: elements)
        state.workspaces.append(ws)
        persistState()
        return ws
    }

    public func activateWorkspace(id: UUID) {
        guard state.workspaces.contains(where: { $0.id == id }) else { return }
        state.activeWorkspaceID = id
        persistState()
    }

    public func renameWorkspace(id: UUID, newName: String) {
        guard let idx = state.workspaces.firstIndex(where: { $0.id == id }) else { return }
        state.workspaces[idx].name = newName
        persistState()
    }

    public func deleteWorkspace(id: UUID) {
        guard state.workspaces.count > 1, state.activeWorkspaceID != id else { return }
        state.workspaces.removeAll { $0.id == id }
        persistState()
    }

    // MARK: - Dock Import & Native Dock Toggle

    @discardableResult
    public func importDockApps(dryRun: Bool = false) -> (added: [String], alreadyPinned: [String]) {
        let dockApps = DockService.shared.readPersistentDockApps()
        let existing = state.activeWorkspace.elements
        var added: [String] = []
        var alreadyPinned: [String] = []

        for app in dockApps {
            let exists = existing.contains {
                $0.kind == .application && (($0.bundleIdentifier != nil && $0.bundleIdentifier == app.bundleIdentifier) || $0.path == app.path)
            }
            if exists {
                alreadyPinned.append(app.title)
            } else {
                added.append(app.title)
                if !dryRun {
                    pinApplication(name: app.title, bundleID: app.bundleIdentifier, path: app.path)
                }
            }
        }
        return (added, alreadyPinned)
    }

    // MARK: - Backups & Scripting Journal

    @discardableResult
    public func createBackup(origin: BackupOrigin = .manual, note: String? = nil) throws -> (ConfigurationBackup, Bool) {
        let res = try dataStore.createBackup(
            state: state,
            shortcuts: shortcuts,
            origin: origin,
            note: note,
            deduplicate: origin == .manual
        )
        backups = dataStore.listBackups()
        return res
    }

    public func restoreBackup(_ backup: ConfigurationBackup) throws {
        _ = try dataStore.createBackup(
            state: state,
            shortcuts: shortcuts,
            origin: .preRestore,
            note: "Recovery backup before restoring \(backup.createdAt)",
            deduplicate: false
        )
        state = backup.state
        shortcuts = backup.shortcuts
        try dataStore.saveState(state)
        try dataStore.saveShortcuts(shortcuts)
        backups = dataStore.listBackups()
    }

    public func deleteBackup(id: UUID) throws {
        try dataStore.deleteBackup(id: id)
        backups = dataStore.listBackups()
    }

    public func ensurePreScriptingBackup() {
        guard !didCreateScriptingBackupInSession else { return }
        didCreateScriptingBackupInSession = true
        _ = try? createBackup(origin: .preScriptingEdit, note: "Automatic backup before scripted change")
    }

    public func recordScriptChange(summary: String, category: String, previousState: SidebarState) {
        ensurePreScriptingBackup()
        let rec = SettingsChangeRecord(
            summary: summary,
            category: category,
            previousStateSnapshot: previousState
        )
        changeJournal.insert(rec, at: 0)
        if changeJournal.count > 100 {
            changeJournal = Array(changeJournal.prefix(100))
        }
        try? dataStore.saveChanges(changeJournal)
    }

    @discardableResult
    public func undoLastScriptChange() -> SettingsChangeRecord? {
        guard let first = changeJournal.first, let snapshot = first.previousStateSnapshot else { return nil }
        state = snapshot
        changeJournal.removeFirst()
        persistState()
        try? dataStore.saveChanges(changeJournal)
        return first
    }

    @discardableResult
    public func undoScriptChange(id: UUID) -> SettingsChangeRecord? {
        guard let idx = changeJournal.firstIndex(where: { $0.id == id }),
              let snapshot = changeJournal[idx].previousStateSnapshot else { return nil }
        let rec = changeJournal.remove(at: idx)
        state = snapshot
        persistState()
        try? dataStore.saveChanges(changeJournal)
        return rec
    }

    public func setShortcut(id: String, keyCombo: String?, targetAppBundleID: String? = nil) {
        if let idx = shortcuts.firstIndex(where: { $0.id == id }) {
            shortcuts[idx].keyCombo = keyCombo
        } else if let targetAppBundleID {
            shortcuts.append(ShortcutBinding(
                id: id,
                title: "Launch \(targetAppBundleID)",
                group: "Apps",
                keyCombo: keyCombo,
                targetBundleID: targetAppBundleID
            ))
        }
        try? dataStore.saveShortcuts(shortcuts)
        HotKeyService.shared.reload(bindings: shortcuts)
    }
}
