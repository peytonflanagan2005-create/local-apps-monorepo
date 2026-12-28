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

@Test func dreadcastWeatherParserHandlesJSONForecastAndStatusLine() throws {
    let statusJSON = """
    {
      "location": { "name": "Naples, FL" },
      "conditions": {
        "temperature": 77,
        "temperature_unit": "F",
        "feelsLike": 80,
        "humidity": 68,
        "windSpeed": 10,
        "wind_speed_unit": "mph",
        "condition": "Partly Cloudy"
      }
    }
    """.data(using: .utf8)
    let forecastJSON = """
    {
      "temperature_unit": "F",
      "hourly": [
        { "time": "2026-12-28T15:00", "temperature": 79, "condition": "Clear", "precipitationProbability": 10 }
      ],
      "daily": [
        { "day": "Today", "temperatureMax": 82, "temperatureMin": 64, "condition": "Mostly Clear" }
      ]
    }
    """.data(using: .utf8)
    let eventsJSON = """
    {
      "alerts": [
        { "headline": "Small Craft Advisory issued by NWS" }
      ]
    }
    """.data(using: .utf8)

    let res = DreadcastWeatherParser.parse(statusData: statusJSON, forecastData: forecastJSON, eventsData: eventsJSON)
    guard case .success(let snap) = res else {
        Issue.record("Expected Dreadcast parse success")
        return
    }
    #expect(snap.sourceName == "Dreadcast")
    #expect(snap.locationName == "Naples, FL")
    #expect(abs(snap.temperatureCelsius - 25.0) < 0.2)
    #expect(snap.humidityPercent == 68)
    #expect(abs(snap.windKmh - 16.09) < 0.3)
    #expect(snap.activeAlertCount == 1)
    #expect(snap.primaryAlertHeadline == "Small Craft Advisory issued by NWS")
    #expect(snap.hourlyForecast.count == 1)
    #expect(snap.hourlyForecast.first?.label == "15:00")
    #expect(snap.dailyForecast.count == 1)

    let lineRes = DreadcastWeatherParser.parse(statusData: nil, statusLine: "68°F Clear · Miami")
    guard case .success(let lineSnap) = lineRes else {
        Issue.record("Expected status line parse success")
        return
    }
    #expect(lineSnap.locationName == "Miami")
    #expect(abs(lineSnap.temperatureCelsius - 20.0) < 0.2)

    let errData = "{\"error\":{\"code\":\"unavailable\",\"message\":\"Dreadcast didn't start.\"}}".data(using: .utf8)
    let errRes = DreadcastWeatherParser.parse(statusData: errData)
    guard case .failure(let err) = errRes else {
        Issue.record("Expected failure for Dreadcast unavailable payload")
        return
    }
    #expect(err == .cliError(code: "unavailable", message: "Dreadcast didn't start."))
}

@Test func dockTileHelperProtocolParsesEvents() {
    #expect(DockTileHelperProtocol.parseEventLine("{\"event\":\"READY\"}") == .ready)
    let sample = Data([1, 2, 3]).base64EncodedString()
    if case .frame(let badge, let data)? = DockTileHelperProtocol.parseEventLine("{\"event\":\"onFrame\",\"badge\":\"4\",\"pngBase64\":\"\(sample)\"}") {
        #expect(badge == "4")
        #expect(data == Data([1, 2, 3]))
    } else {
        Issue.record("Expected onFrame parsed event")
    }
    #expect(DockTileHelperProtocol.parseEventLine("{\"event\":\"onClear\",\"badge\":\"\"}") == .clear(badge: nil))
}

@Test func appContextParserParsesTabsAndNotes() {
    let rawTabs = "1\u{1F}2\u{1F}Docs\u{1F}https://example.com\n"
    let tabs = AppContextParser.parseDelimitedItems(rawTabs, kind: .browserTab, bundleID: "com.apple.Safari")
    #expect(tabs.count == 1)
    #expect(tabs[0].windowIndex == 1)
    #expect(tabs[0].tabIndex == 2)
    #expect(tabs[0].title == "Docs")
    #expect(tabs[0].subtitle == "https://example.com")

    let rawNotes = "Todo List\u{1F}Notes\u{1F}x-coredata://note-1\n"
    let notes = AppContextParser.parseDelimitedItems(rawNotes, kind: .note, bundleID: "com.apple.Notes")
    #expect(notes.count == 1)
    #expect(notes[0].targetID == "x-coredata://note-1")
}

@Test func smartStackResolvesDynamicAppsAndTitleBarGeometry() throws {
    let mail = RunningAppInfo(pid: 10, bundleIdentifier: "com.apple.mail", localizedName: "Mail", bundleURL: nil, launchDate: nil, isActive: false, isHidden: false, isFinishedLaunching: true, badgeText: "3")
    let safari = RunningAppInfo(pid: 11, bundleIdentifier: "com.apple.Safari", localizedName: "Safari", bundleURL: nil, launchDate: nil, isActive: true, isHidden: false, isFinishedLaunching: true, badgeText: nil)
    let notes = RunningAppInfo(pid: 12, bundleIdentifier: "com.apple.Notes", localizedName: "Notes", bundleURL: nil, launchDate: nil, isActive: false, isHidden: false, isFinishedLaunching: true, badgeText: nil)

    let minWin = WindowInfo(windowID: 1, pid: 11, bundleIdentifier: "com.apple.Safari", ownerName: "Safari", title: "Tab", bounds: CGRect(x: 0, y: 0, width: 600, height: 400), screenID: "1", isMinimized: true, isFullscreen: false, isOnScreen: false, spaceID: 1, spaceOrdinal: 1)
    let visWin = WindowInfo(windowID: 2, pid: 10, bundleIdentifier: "com.apple.mail", ownerName: "Mail", title: "Inbox", bounds: CGRect(x: 100, y: 100, width: 700, height: 500), screenID: "1", isMinimized: false, isFullscreen: false, isOnScreen: true, spaceID: 1, spaceOrdinal: 1)

    let attn = BarItemResolver.smartStackApps(for: .needsAttention, runningApps: [mail, safari, notes], windows: [minWin, visWin])
    #expect(attn.map(\.localizedName) == ["Mail"])

    let minimized = BarItemResolver.smartStackApps(for: .minimized, runningApps: [mail, safari, notes], windows: [minWin, visWin])
    #expect(minimized.map(\.localizedName) == ["Safari"])

    let noWin = BarItemResolver.smartStackApps(for: .withoutWindows, runningApps: [mail, safari, notes], windows: [minWin, visWin])
    #expect(Set(noWin.map(\.localizedName)) == Set(["Safari", "Notes"]))

    #expect(TitleBarDoubleClickService.isPointInTitleBar(CGPoint(x: 250, y: 115), windowBounds: visWin.bounds) == true)
    #expect(TitleBarDoubleClickService.isPointInTitleBar(CGPoint(x: 120, y: 115), windowBounds: visWin.bounds) == false) // traffic lights zone
    #expect(TitleBarDoubleClickService.isPointInTitleBar(CGPoint(x: 250, y: 250), windowBounds: visWin.bounds) == false) // body

    // Backward-compatible ScreenStyle decoding when weatherProvider is omitted
    let legacyData = try JSONEncoder().encode(ScreenStyle())
    var obj = try JSONSerialization.jsonObject(with: legacyData) as! [String: Any]
    obj.removeValue(forKey: "weatherProvider")
    let stripped = try JSONSerialization.data(withJSONObject: obj)
    let decoded = try JSONDecoder().decode(ScreenStyle.self, from: stripped)
    #expect(decoded.weatherProvider == .auto)

    // Preview card geometry preserves aspect ratio across landscape & portrait windows
    let wide = WindowService.previewCardSize(for: CGRect(x: 0, y: 0, width: 1600, height: 1000), targetHeight: 140)
    #expect(wide.height == 140)
    #expect(abs(wide.width - 224) <= 1)

    let portrait = WindowService.previewCardSize(for: CGRect(x: 0, y: 0, width: 400, height: 800), targetHeight: 140)
    #expect(portrait.height == 140)
    #expect(portrait.width >= 90 && portrait.width < portrait.height)
}

@Test func batterySmartBatteryTelemetryAndAlDenteStateParsing() {
    let props: [String: Any] = [
        "CycleCount": 142,
        "DesignCapacity": 5000,
        "AppleRawMaxCapacity": 4650,
        "MaxCapacity": 4700,
        "Temperature": 3045,
        "Voltage": 12400,
        "InstantAmperage": 2000,
        "AdapterDetails": [
            "Watts": 67,
            "Name": "Apple 67W USB-C"
        ]
    ]
    let t = BatteryService.parseSmartBatteryProperties(props)
    #expect(t.cycleCount == 142)
    #expect(t.hardwareHealthPercent == 93)
    #expect(t.healthPercent == 94)
    #expect(t.temperatureCelsius != nil && abs(t.temperatureCelsius! - 31.35) < 0.2)
    #expect(t.adapterWatts == 67)
    #expect(t.adapterName == "Apple 67W USB-C")
    #expect(t.batteryWatts != nil && abs(t.batteryWatts! - 24.8) < 0.1)

    let defaultsDict: [String: Any] = [
        "chargeVal": 80,
        "allowChargeLimitsBelow80": 0,
        "sailingMode": 1,
        "sailingLevel": 5,
        "heatProtectMode": 1,
        "maxTemperature": 33.5,
        "automaticDischarge": 1
    ]
    let al = AlDenteState.from(defaultsDict: defaultsDict, isInstalled: true, isRunning: true)
    #expect(al.chargeLimit == 80)
    #expect(al.sailingModeEnabled == true)
    #expect(al.sailingLevel == 5)
    #expect(al.heatProtectionEnabled == true)
    #expect(abs(al.maxTemperatureCelsius - 33.5) < 0.01)

    let snap = BatterySnapshot(
        hasBattery: true,
        percentage: 80,
        isCharging: false,
        isCharged: false,
        isPluggedIn: true,
        timeRemainingMinutes: nil,
        telemetry: t
    )
    #expect(snap.statusText(alDente: al) == "Sailing (75–80%)")
}

@Test func popoverClampingStaysInsideVisibleFrame() {
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let bottomBar = CGRect(x: 100, y: 6, width: 1240, height: 54)
    let rightEdgeClick = CGPoint(x: 1420, y: 24)
    let rectBottomRight = WindowSnapService.clampedPopoverRect(
        position: .bottom,
        barFrame: bottomBar,
        visibleFrame: visible,
        preferredSize: CGSize(width: 420, height: 340),
        anchorPoint: rightEdgeClick,
        margin: 10
    )
    #expect(rectBottomRight.maxX <= visible.maxX - 10)
    #expect(rectBottomRight.minX >= visible.minX + 10)
    #expect(rectBottomRight.maxY <= visible.maxY - 10)
    #expect(rectBottomRight.minY >= visible.minY + 10)

    // Oversized popover shrinks cleanly to stay within visibleFrame
    let huge = WindowSnapService.clampedPopoverRect(
        position: .right,
        barFrame: CGRect(x: 1380, y: 0, width: 54, height: 875),
        visibleFrame: visible,
        preferredSize: CGSize(width: 2000, height: 1500),
        anchorPoint: CGPoint(x: 1400, y: 10),
        margin: 10
    )
    #expect(huge.width <= visible.width - 20)
    #expect(huge.height <= visible.height - 20)
    #expect(huge.minX >= visible.minX + 10)
    #expect(huge.minY >= visible.minY + 10)
}

@MainActor
@Test func screenCaptureDoesNotDefaultToDeniedWithoutFailure() {
    #expect(ScreenCaptureService.shared.screenCaptureAccessDenied == false)
}

@Test func autoUpdateLoopDecisionPreventsDuplicateInstalls() {
    let zipAsset = SidebarGitHubAsset(name: "SidebarLocal.app.zip", browserDownloadURL: URL(string: "https://example.com/SidebarLocal.app.zip")!)
    let rel = SidebarGitHubRelease(tagName: "sidebar-v1.0.2", name: "1.0.2", body: nil, htmlURL: URL(string: "https://example.com")!, draft: false, prerelease: false, assets: [zipAsset])

    #expect(GitHubReleaseUpdaterService.shouldAutoInstall(release: rel, currentVersion: "1.0.0", lastInstalledTag: nil, autoInstallEnabled: true) == true)
    #expect(GitHubReleaseUpdaterService.shouldAutoInstall(release: rel, currentVersion: "1.0.2", lastInstalledTag: nil, autoInstallEnabled: true) == false)
    #expect(GitHubReleaseUpdaterService.shouldAutoInstall(release: rel, currentVersion: "1.0.0", lastInstalledTag: "sidebar-v1.0.2", autoInstallEnabled: true) == false)
    #expect(GitHubReleaseUpdaterService.shouldAutoInstall(release: rel, currentVersion: "1.0.0", lastInstalledTag: nil, autoInstallEnabled: false) == false)
}

@MainActor
@Test func permissionServiceRefreshUpdatesTimestamp() {
    let before = PermissionService.shared.lastRefreshedAt
    PermissionService.shared.refresh()
    #expect(PermissionService.shared.lastRefreshedAt >= before)
}

@Test func rawWindowFilteringRejectsPhantomOffscreenWindows() {
    let large = CGRect(x: 0, y: 0, width: 900, height: 600)
    let small = CGRect(x: 0, y: 0, width: 80, height: 80)

    // Invisible alpha == 0 backing windows are always excluded
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: true, alpha: 0, bounds: large, resolvedTitle: "Helper", hasAXMatch: true, axListWasAvailable: true) == false)
    // Off-screen phantom with no AX match when app has AX windows is excluded
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: false, alpha: 1, bounds: large, resolvedTitle: "Backing", hasAXMatch: false, axListWasAvailable: true) == false)
    // Untitled off-screen window when AX unavailable is excluded
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: false, alpha: 1, bounds: large, resolvedTitle: "", hasAXMatch: false, axListWasAvailable: false) == false)
    // Small off-screen panel is excluded
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: false, alpha: 1, bounds: small, resolvedTitle: "Status", hasAXMatch: true, axListWasAvailable: true) == false)
    // Genuine minimized/other-Space standard AX window IS included
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: false, alpha: 1, bounds: large, resolvedTitle: "Inbox", hasAXMatch: true, axListWasAvailable: true, matchedAXSubrole: "AXStandardWindow") == true)
    // Onscreen real window is included
    #expect(WindowService.shouldIncludeRawWindow(isOnScreen: true, alpha: 1, bounds: large, resolvedTitle: "Document", hasAXMatch: true, axListWasAvailable: true) == true)
}

@MainActor
@Test func sidebarStoreDragReorderAndCrossAreaMoves() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let ds = DataStore(baseDirectory: dir)
    let store = SidebarStore(dataStore: ds)
    store.state.workspaces = [
        Workspace(name: "Test", elements: [
            SidebarElement(kind: .application, title: "Safari", bundleIdentifier: "com.apple.Safari", area: .default),
            SidebarElement(kind: .application, title: "Mail", bundleIdentifier: "com.apple.mail", area: .default),
            SidebarElement(kind: .link, title: "Downloads", path: "/Users/test/Downloads", area: .end)
        ])
    ]
    store.state.activeWorkspaceID = store.state.workspaces[0].id
    store.state.settings.sortingMode = .alphabetical

    let safariID = store.state.activeWorkspace.elements[0].id
    let mailID = store.state.activeWorkspace.elements[1].id
    let downloadsID = store.state.activeWorkspace.elements[2].id

    // Drag Safari onto Mail -> Safari moves after Mail and switches off alphabetical lock
    store.moveElement(id: safariID, relativeTo: mailID, targetArea: .default)
    #expect(store.state.settings.sortingMode == .default)
    #expect(store.state.activeWorkspace.elements.prefix(2).map(\.title) == ["Mail", "Safari"])

    // Drag Downloads folder from .end to before Mail in .start
    store.moveElement(id: downloadsID, relativeTo: mailID, targetArea: .start)
    let movedDownloads = store.state.activeWorkspace.elements.first { $0.id == downloadsID }
    #expect(movedDownloads?.area == .start)
    #expect(store.state.activeWorkspace.elements.map(\.title) == ["Downloads", "Mail", "Safari"])

    // Dragging an unpinned running app pins it right next to target
    let notesID = store.pinOrMoveRunningApp(
        title: "Notes",
        bundleID: "com.apple.Notes",
        path: "/System/Applications/Notes.app",
        relativeTo: safariID,
        targetArea: .default
    )
    #expect(store.state.activeWorkspace.elements.contains { $0.id == notesID && $0.title == "Notes" })

    // Reorder across unpinned + pinned items & test same-area moveElement(id:by:)
    let previewID = store.reorderForDrag(
        draggedElementID: nil,
        draggedApp: ("Preview", "com.apple.Preview", "/System/Applications/Preview.app"),
        targetElementID: nil,
        targetApp: ("Calendar", "com.apple.iCal", "/System/Applications/Calendar.app"),
        targetArea: .default
    )
    #expect(previewID != nil)
    let defaultTitlesBefore = store.state.activeWorkspace.elements.filter { $0.area == .default }.map(\.title)
    #expect(defaultTitlesBefore.contains("Preview"))
    #expect(defaultTitlesBefore.contains("Calendar"))
    store.moveElement(id: mailID, by: 1)
    let defaultTitlesAfter = store.state.activeWorkspace.elements.filter { $0.area == .default }.map(\.title)
    #expect(defaultTitlesAfter.firstIndex(of: "Mail")! > 0)
}

@Test func autoHiddenBarSlideAndEdgeTriggerGeometry() {
    let screen = CGRect(x: 0, y: 0, width: 1710, height: 1073)
    let visibleBottom = CGRect(x: 400, y: 6, width: 910, height: 56)

    let loweredBottom = WindowSnapService.autoHiddenBarFrame(visibleBarFrame: visibleBottom, screenFrame: screen, position: .bottom)
    #expect(loweredBottom.maxY <= screen.minY + 0.5)
    #expect(loweredBottom.size == visibleBottom.size)

    let peekedBottom = WindowSnapService.autoHiddenBarFrame(visibleBarFrame: visibleBottom, screenFrame: screen, position: .bottom, peekVisiblePercentage: 10)
    #expect(peekedBottom.maxY > screen.minY)
    #expect(peekedBottom.maxY < visibleBottom.minY + 10)

    let visibleLeft = CGRect(x: 6, y: 200, width: 56, height: 600)
    let loweredLeft = WindowSnapService.autoHiddenBarFrame(visibleBarFrame: visibleLeft, screenFrame: screen, position: .left)
    #expect(loweredLeft.maxX <= screen.minX + 0.5)

    let fullTrigger = WindowSnapService.edgeTriggerRect(screenFrame: screen, visibleBarFrame: visibleBottom, position: .bottom, limitToBar: false)
    #expect(fullTrigger.width == screen.width)
    let limitedTrigger = WindowSnapService.edgeTriggerRect(screenFrame: screen, visibleBarFrame: visibleBottom, position: .bottom, limitToBar: true)
    #expect(limitedTrigger.width == visibleBottom.width)
    #expect(limitedTrigger.minX == visibleBottom.minX)
}
