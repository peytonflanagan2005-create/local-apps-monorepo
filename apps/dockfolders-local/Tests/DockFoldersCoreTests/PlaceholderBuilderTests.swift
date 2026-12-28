import Foundation
import Testing
@testable import DockFoldersCore

@Test func placeholderBundleCreation() throws {
    let tempRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("DockFoldersPlaceholderTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    let builder = PlaceholderAppBuilder(placeholdersRoot: tempRoot)
    let item = FolderItem(
        bundleIdentifier: "com.apple.Finder",
        displayName: "Finder",
        appPath: "/System/Library/CoreServices/Finder.app",
        isApplication: true
    )
    let folder = DockFolder(name: "Test Folder", apps: [item])
    let appURL = try builder.buildOrUpdatePlaceholder(for: folder, registerWithDock: false)

    let execURL = appURL.appendingPathComponent("Contents/MacOS/DockFolderPlaceholder")
    let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
    let icnsURL = appURL.appendingPathComponent("Contents/Resources/AppIcon.icns")

    #expect(appURL.lastPathComponent == "Test Folder.app")
    #expect(FileManager.default.isExecutableFile(atPath: execURL.path))
    #expect(FileManager.default.fileExists(atPath: plistURL.path))
    #expect(FileManager.default.fileExists(atPath: icnsURL.path))
}
