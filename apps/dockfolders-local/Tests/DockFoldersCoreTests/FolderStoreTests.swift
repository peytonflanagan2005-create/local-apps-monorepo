import Foundation
import Testing
@testable import DockFoldersCore

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("DockFoldersTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func roundTripPersistence() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("folders.json")
    let store = FolderStore(saveURL: fileURL)
    let folder = store.createFolder(name: "Utilities")
    let item = FolderItem(
        bundleIdentifier: "com.apple.Terminal",
        displayName: "Terminal",
        appPath: "/System/Applications/Utilities/Terminal.app",
        isApplication: true
    )
    store.addItem(item, toFolderID: folder.id)
    store.save(synchronous: true)

    let reloaded = FolderStore(saveURL: fileURL)
    #expect(reloaded.folders.count == 1)
    #expect(reloaded.folders.first?.name == "Utilities")
    #expect(reloaded.folders.first?.apps.first?.displayName == "Terminal")
}

@Test func corruptFileCreatesBackup() throws {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileURL = dir.appendingPathComponent("folders.json")
    try Data("not-valid-json".utf8).write(to: fileURL)

    let store = FolderStore(saveURL: fileURL)
    #expect(store.folders.isEmpty)

    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    #expect(files.contains { $0.hasPrefix("folders.unreadable-") })
}

@Test func settingsManagerPersistence() {
    let suiteName = "DockFoldersTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let manager = SettingsManager(defaults: defaults)
    manager.hideMenuBarIcon = true
    manager.expandedFolderStyle = .list
    manager.gestureMap.bindings[.hover] = .expand

    let reloaded = SettingsManager(defaults: defaults)
    #expect(reloaded.hideMenuBarIcon == true)
    #expect(reloaded.expandedFolderStyle == .list)
    #expect(reloaded.gestureMap.action(for: .hover) == .expand)
}
