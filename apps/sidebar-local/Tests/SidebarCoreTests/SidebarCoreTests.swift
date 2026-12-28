import Foundation
import Testing
@testable import SidebarCore

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("sidebar-local-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func dataStoreRoundTripAndCorruptPreservation() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = DataStore(baseDirectory: dir)
    var state = SidebarState.defaultState()
    state.sharedStyle.iconSize = 58
    state.settings.preventOverlapping = true
    try store.saveState(state)

    let loaded = store.loadState()
    #expect(loaded.sharedStyle.iconSize == 58)
    #expect(loaded.settings.preventOverlapping)

    try Data("not-valid-json".utf8).write(to: store.stateFileURL)
    let fallback = store.loadState()
    #expect(fallback.sharedStyle.iconSize == 44)
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    #expect(files.contains { $0.hasPrefix("state.unreadable-") })
}

@Test func backupDeduplication() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let dataStore = DataStore(baseDirectory: dir)
    let state = SidebarState.defaultState()
    let shortcuts = DataStore.defaultShortcuts()

    let first = try dataStore.createBackup(state: state, shortcuts: shortcuts, origin: .manual, deduplicate: true)
    #expect(first.createdNew)
    let second = try dataStore.createBackup(state: state, shortcuts: shortcuts, origin: .manual, deduplicate: true)
    #expect(!second.createdNew)
    #expect(first.backup.id == second.backup.id)
}

@Test func settingsRegistrySearchValidationAndPerScreen() throws {
    let registry = SettingsRegistry.shared
    let matches = registry.searchSettings(query: "icon size")
    #expect(matches.contains { $0.id == "style.iconSize" })

    var state = SidebarState.defaultState()
    state.settings.individualStylingPerScreen = true

    let res = try registry.setValue(id: "style.iconSize", value: .number(64), in: &state, screenID: "disp-2")
    #expect(res.changed)
    #expect(try registry.getValue(id: "style.iconSize", in: state, screenID: "disp-2") == .number(64))
    #expect(try registry.getValue(id: "style.iconSize", in: state, screenID: "disp-1") == .number(44))

    #expect(throws: (any Error).self) {
        try registry.setValue(id: "style.iconSize", value: .number(999), in: &state)
    }
    #expect(throws: (any Error).self) {
        try registry.setValue(id: "style.screenPosition", value: .string("diagonal"), in: &state)
    }
}

@Test func windowSnapFrameGeometry() {
    let visible = CGRect(x: 0, y: 0, width: 1600, height: 900)
    let left = WindowSnapService.snapFrame(for: .leftHalf, visibleCocoaFrame: visible, primaryScreenHeight: 900)
    #expect(left == CGRect(x: 0, y: 0, width: 800, height: 900))

    let topRight = WindowSnapService.snapFrame(for: .topRightQuarter, visibleCocoaFrame: visible, primaryScreenHeight: 900)
    #expect(topRight == CGRect(x: 800, y: 0, width: 800, height: 450))

    let centerThird = WindowSnapService.snapFrame(for: .centerThird, visibleCocoaFrame: visible, primaryScreenHeight: 900)
    #expect(abs(centerThird.width - (1600.0 / 3.0)) < 0.5)
}

@Test func folderPeekListingAndErrors() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    try Data("alpha".utf8).write(to: dir.appendingPathComponent("b.txt"))
    try Data("beta-longer".utf8).write(to: dir.appendingPathComponent("a.txt"))

    let byName = try FolderPeekService.shared.listContents(of: dir, sortBy: .name, direction: .ascending)
    #expect(byName.map(\.name) == ["a.txt", "b.txt"])

    let bySize = try FolderPeekService.shared.listContents(of: dir, sortBy: .size, direction: .ascending)
    #expect(bySize.map(\.name) == ["b.txt", "a.txt"])

    #expect(throws: (any Error).self) {
        try FolderPeekService.shared.listContents(of: dir.appendingPathComponent("missing"))
    }
}

@Test func dockServicePersistentAppsParsing() {
    let suite = "at.sidebarlocal.test.dock.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    defaults.set([
        [
            "tile-data": [
                "file-label": "Safari",
                "bundle-identifier": "com.apple.Safari",
                "file-data": ["_CFURLString": "file:///Applications/Safari.app/"]
            ]
        ]
    ], forKey: "persistent-apps")

    let apps = DockService.shared.readPersistentDockApps(from: defaults)
    #expect(apps.count == 1)
    #expect(apps.first?.title == "Safari")
    #expect(apps.first?.bundleIdentifier == "com.apple.Safari")
}

@Test func hotKeyParsing() {
    #expect(HotKeyService.parseCombo("cmd+shift+k") != nil)
    #expect(HotKeyService.parseCombo("ctrl+option+left") != nil)
    #expect(HotKeyService.parseCombo("cmd+unknownkey") == nil)
}

@Test @MainActor func mcpServerGatingSetSettingsAndUndo() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = SidebarStore(dataStore: DataStore(baseDirectory: dir))
    let mcp = MCPServer(store: store)

    let blocked = mcp.executeTool(name: "list_screens", arguments: [:])
    #expect(blocked["isError"] as? Bool == true)

    store.state.settings.allowScripting = true
    store.state.settings.allowScriptingChanges = true

    let setRes = mcp.executeTool(name: "set_settings", arguments: [
        "changes": [["id": "style.iconSize", "value": 52]]
    ])
    #expect(setRes["isError"] == nil)
    #expect(store.state.sharedStyle.iconSize == 52)
    #expect(store.changeJournal.count == 1)

    let undoRes = mcp.executeTool(name: "undo_last_change", arguments: [:])
    #expect(undoRes["isError"] == nil)
    #expect(store.state.sharedStyle.iconSize == 44)
}

@Test func appcastXMLParsingAndVersionComparison() {
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
      <channel>
        <item>
          <title>Version 2.4.0</title>
          <pubDate>Mon, 28 Dec 2026 10:00:00 +0000</pubDate>
          <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
          <enclosure url="https://download.sidebarapp.net/Sidebar%202.4.0.dmg"
                     sparkle:version="240"
                     sparkle:shortVersionString="2.4.0"
                     length="30000000"
                     type="application/octet-stream" />
        </item>
      </channel>
    </rss>
    """
    let releases = UpstreamUpdateService.parseAppcastXML(Data(xml.utf8))
    #expect(releases.count == 1)
    #expect(releases.first?.shortVersion == "2.4.0")
    #expect(releases.first?.version == "240")
    #expect(releases.first?.downloadURL?.absoluteString == "https://download.sidebarapp.net/Sidebar%202.4.0.dmg")
    #expect(UpstreamUpdateService.compareVersions("2.4.0", "2.3.2") == 1)
    #expect(UpstreamUpdateService.compareVersions("2.3.2", "2.3.2") == 0)
}

@Test func upstreamDeltaComputation() {
    let delta = UpstreamUpdateService.computeDelta(
        baselineVersion: "2.3.2",
        targetVersion: "2.4.0",
        baselineStrings: ["Settings.General.Title"],
        targetStrings: ["Settings.General.Title", "Settings.NewFeature.Title"],
        baselineModules: ["Sidebar/AppDelegate.swift"],
        targetModules: ["Sidebar/AppDelegate.swift", "Sidebar/NewFeature.swift"],
        baselineSettingIDs: ["style.iconSize"],
        targetSettingIDs: ["style.iconSize", "style.newFeature"],
        baselineFrameworks: ["/System/Library/Frameworks/AppKit.framework"],
        targetFrameworks: ["/System/Library/Frameworks/AppKit.framework"]
    )
    #expect(delta.addedLocalizationKeys == ["Settings.NewFeature.Title"])
    #expect(delta.addedSwiftModules == ["Sidebar/NewFeature.swift"])
    #expect(delta.addedSettingIDs == ["style.newFeature"])
    #expect(delta.toMarkdown().contains("2.3.2 → 2.4.0"))
}

@Test func changedBinaryDetection() {
    let base = ["Sidebar": "aaa", "Sparkle": "bbb"]
    let target = ["Sidebar": "ccc", "Sparkle": "bbb", "NewHelper": "ddd"]
    let changed = UpstreamUpdateService.changedBinaries(baselineHashes: base, targetHashes: target)
    #expect(changed == ["NewHelper", "Sidebar"])
}

@Test func stackSuppressesGroupedRunningAppsFromMainBar() {
    let chrome = SidebarElement(
        kind: .application,
        title: "Google Chrome",
        bundleIdentifier: "com.google.Chrome",
        path: "/Applications/Google Chrome.app"
    )
    let slack = SidebarElement(
        kind: .application,
        title: "Slack",
        bundleIdentifier: "com.tinyspeck.slackmacgap",
        path: "/Applications/Slack.app"
    )
    let stack = SidebarElement(
        kind: .stack,
        title: "Work Folder",
        stackChildIDs: [chrome.id, slack.id]
    )
    var state = SidebarState.defaultState()
    state.activeWorkspace.elements = [chrome, slack, stack]
    state.settings.hideGroupedRunningAppsFromMainBar = true

    let running = [
        RunningAppInfo(pid: 101, bundleIdentifier: "com.google.Chrome", localizedName: "Google Chrome", bundleURL: nil, launchDate: nil, isActive: true, isHidden: false, isFinishedLaunching: true, badgeText: "3"),
        RunningAppInfo(pid: 102, bundleIdentifier: "com.apple.Notes", localizedName: "Notes", bundleURL: nil, launchDate: nil, isActive: false, isHidden: false, isFinishedLaunching: true, badgeText: nil)
    ]

    let resolved = BarItemResolver.resolve(
        state: state,
        screenID: "disp-1",
        isMainScreen: true,
        runningApps: running,
        windows: [],
        frontmostPID: 101
    )

    // Only the Work Folder stack and ungrouped Notes appear on the bar; Chrome does not clutter the bar
    #expect(resolved.count == 2)
    let resolvedStack = resolved.first { $0.displayTitle == "Work Folder" }
    #expect(resolvedStack?.isRunning == true)
    #expect(resolvedStack?.isFrontmost == true)
    #expect(resolvedStack?.badgeText == "3")
    #expect(!resolved.contains { $0.displayTitle == "Google Chrome" })
    #expect(resolved.contains { $0.displayTitle == "Notes" })
}

@Test func dockFoldersLocalImportConvertsToStacks() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let sampleJSON = """
    [
      {
        "id": "11111111-1111-1111-1111-111111111111",
        "name": "Browsers",
        "apps": [
          {
            "id": "22222222-2222-2222-2222-222222222222",
            "bundleIdentifier": "com.apple.Safari",
            "displayName": "Safari",
            "appPath": "/Applications/Safari.app",
            "isApplication": true
          }
        ],
          "settings": {
          "expandedLayoutStyle": "list",
          "iconMode": "stack",
          "staticIconData": "AQID",
          "pinnedAppEnabled": true,
          "pinnedAppBundleID": "com.apple.Safari"
        }
      }
    ]
    """
    let fileURL = dir.appendingPathComponent("folders.json")
    try Data(sampleJSON.utf8).write(to: fileURL)

    let imported = try DockFoldersImportService.shared.readFolders(from: fileURL)
    let elements = DockFoldersImportService.shared.convertFoldersToElements(imported, iconsDirectory: dir)
    #expect(elements.count == 2)
    let stack = elements.first { $0.kind == .stack }
    #expect(stack?.title == "Browsers")
    #expect(stack?.stackOptions.stackView == .list)
    #expect(stack?.stackOptions.stackIconMode == .stack)
    #expect(stack?.stackOptions.pinnedAppBundleID == "com.apple.Safari")
    #expect(stack?.stackChildIDs.count == 1)

    // Reconcile preserves manual elements and replaces/updates synced ones without duplicating
    let manualApp = SidebarElement(kind: .application, title: "Terminal", bundleIdentifier: "com.apple.Terminal")
    let reconciled1 = DockFoldersImportService.shared.reconcileFolders(imported, into: [manualApp], iconsDirectory: dir)
    let reconciled2 = DockFoldersImportService.shared.reconcileFolders(imported, into: reconciled1, iconsDirectory: dir)
    #expect(reconciled2.filter { $0.kind == .stack }.count == 1)
    #expect(reconciled2.contains { $0.title == "Terminal" && $0.externalSourceID == nil })
}

@Test func gitHubReleaseTagPrefixMatching() {
    #expect(GitHubReleaseUpdaterService.isVersion("sidebar-v1.0.1", newerThan: "1.0.0") == true)
    #expect(GitHubReleaseUpdaterService.isVersion("sidebar-v1.0.0", newerThan: "1.0.0") == false)
    let releases = [
        SidebarGitHubRelease(tagName: "dockfolders-v1.0.12", name: "DockFolders", body: nil, htmlURL: URL(string: "https://github.com")!, draft: false, prerelease: false, assets: []),
        SidebarGitHubRelease(tagName: "sidebar-v1.0.1", name: "SidebarLocal", body: nil, htmlURL: URL(string: "https://github.com")!, draft: false, prerelease: false, assets: [])
    ]
    let matched = GitHubReleaseUpdaterService.selectMatchingRelease(from: releases, tagPrefix: "sidebar-v")
    #expect(matched?.tagName == "sidebar-v1.0.1")
}
