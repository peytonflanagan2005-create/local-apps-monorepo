import Testing
@testable import DockFoldersCore

@Test func instantScannerFindsSystemApps() {
    let sets = InstantScanner.scanInstalledInstants()
    #expect(!sets.isEmpty)
}

@Test func hotKeyManagerLifecycle() {
    let manager = HotKeyManager()
    manager.unregisterAll()
}

@Test func gitHubVersionComparison() {
    #expect(GitHubUpdaterService.isVersion("v1.0.1", newerThan: "1.0.0") == true)
    #expect(GitHubUpdaterService.isVersion("dockfolders-v1.0.12", newerThan: "1.0.11") == true)
    #expect(GitHubUpdaterService.isVersion("v1.2.0", newerThan: "1.1.9") == true)
    #expect(GitHubUpdaterService.isVersion("v1.0.0", newerThan: "1.0.0") == false)
    #expect(GitHubUpdaterService.isVersion("0.9.9", newerThan: "1.0.0") == false)
}
