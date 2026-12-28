import AppKit
import Foundation

public final class PlaceholderAppBuilder {
    public let placeholdersRoot: URL

    public init(placeholdersRoot: URL? = nil) {
        if let placeholdersRoot {
            self.placeholdersRoot = placeholdersRoot
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.placeholdersRoot = appSupport
                .appendingPathComponent("DockFoldersLocal", isDirectory: true)
                .appendingPathComponent("Placeholders", isDirectory: true)
        }
    }

    @discardableResult
    public func buildOrUpdatePlaceholder(for folder: DockFolder, registerWithDock: Bool = true) throws -> URL {
        let fm = FileManager.default
        let shortID = String(folder.id.uuidString.prefix(8))
        let folderContainer = placeholdersRoot.appendingPathComponent(shortID, isDirectory: true)
        try fm.createDirectory(at: folderContainer, withIntermediateDirectories: true)

        let sanitized = sanitizeFileName(folder.name)
        let appURL = folderContainer.appendingPathComponent("\(sanitized).app", isDirectory: true)

        // Remove any older differently-named placeholder in this folder's slot
        if let existing = try? fm.contentsOfDirectory(at: folderContainer, includingPropertiesForKeys: nil) {
            for entry in existing where entry.pathExtension == "app" && entry.lastPathComponent != appURL.lastPathComponent {
                try? fm.removeItem(at: entry)
            }
        }

        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)

        try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        // Executable script
        let execURL = macOSURL.appendingPathComponent("DockFolderPlaceholder")
        let script = "#!/bin/bash\n# DockFoldersLocal placeholder\nexit 0\n"
        try Data(script.utf8).write(to: execURL, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        // Info.plist
        let plist: [String: Any] = [
            "CFBundleExecutable": "DockFolderPlaceholder",
            "CFBundleIdentifier": folder.placeholderBundleID,
            "CFBundleDisplayName": folder.name,
            "CFBundleName": folder.name,
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "\(folder.iconVersion)",
            "LSBackgroundOnly": true,
            "NSHighResolutionCapable": true,
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"), options: [.atomic])

        // AppIcon.icns
        let renderedIcon = FolderIconRenderer.renderFolderIcon(for: folder)
        let icnsURL = resourcesURL.appendingPathComponent("AppIcon.icns")
        try FolderIconRenderer.writeICNS(image: renderedIcon, to: icnsURL)

        // Touch bundle so Finder & Dock pick up the updated icon
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: appURL.path)

        if registerWithDock {
            registerBundle(at: appURL)
        }

        return appURL
    }

    public func deletePlaceholder(for folder: DockFolder) {
        let shortID = String(folder.id.uuidString.prefix(8))
        let folderContainer = placeholdersRoot.appendingPathComponent(shortID, isDirectory: true)
        try? FileManager.default.removeItem(at: folderContainer)
        if let path = folder.placeholderAppPath {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private func registerBundle(at appURL: URL) {
        let lsregisterPath = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
        if FileManager.default.isExecutableFile(atPath: lsregisterPath) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: lsregisterPath)
            proc.arguments = ["-f", appURL.path]
            try? proc.run()
            proc.waitUntilExit()
        }
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.dock.applicationshavechanged"),
            object: nil
        )
    }

    private func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Folder" : cleaned
    }
}
