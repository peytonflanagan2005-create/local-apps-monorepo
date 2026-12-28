import AppKit
import Foundation

public struct ImportedDockApp: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let bundleIdentifier: String?
    public let path: String
}

/// Manages importing persistent apps from the macOS Dock and hiding/restoring native Dock preferences.
public final class DockService: @unchecked Sendable {
    public static let shared = DockService()

    public init() {}

    /// Reads persistent application tiles from `com.apple.dock` preferences.
    public func readPersistentDockApps(from defaults: UserDefaults? = UserDefaults(suiteName: "com.apple.dock")) -> [ImportedDockApp] {
        guard let dockDefaults = defaults,
              let persistentApps = dockDefaults.array(forKey: "persistent-apps") as? [[String: Any]] else {
            return []
        }

        var results: [ImportedDockApp] = []
        for entry in persistentApps {
            guard let tileData = entry["tile-data"] as? [String: Any],
                  let fileData = tileData["file-data"] as? [String: Any],
                  let rawURL = fileData["_CFURLString"] as? String else {
                continue
            }
            let url = URL(string: rawURL) ?? URL(fileURLWithPath: rawURL)
            let path = url.path
            let bundle = Bundle(path: path)
            let bundleID = (tileData["bundle-identifier"] as? String) ?? bundle?.bundleIdentifier
            let label = (tileData["file-label"] as? String)
                ?? FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            let id = bundleID ?? path
            results.append(ImportedDockApp(id: id, title: label, bundleIdentifier: bundleID, path: path))
        }
        return results
    }

    public func captureDockSettingsSnapshot() -> [String: String] {
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        var snapshot: [String: String] = [:]
        if let autohide = dockDefaults?.object(forKey: "autohide") as? Bool {
            snapshot["autohide"] = autohide ? "true" : "false"
        }
        if let delay = dockDefaults?.object(forKey: "autohide-delay") as? Double {
            snapshot["autohide-delay"] = String(delay)
        }
        if let minToApp = dockDefaults?.object(forKey: "minimize-to-application") as? Bool {
            snapshot["minimize-to-application"] = minToApp ? "true" : "false"
        }
        return snapshot
    }

    public func setNativeDockHidden(_ hidden: Bool, state: inout SidebarState) {
        if hidden {
            if state.dockBackupSnapshot == nil {
                state.dockBackupSnapshot = captureDockSettingsSnapshot()
            }
            runDefaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
            restartDock()
        } else {
            restoreNativeDock(from: state.dockBackupSnapshot)
            state.dockBackupSnapshot = nil
        }
    }

    public func restoreNativeDock(from snapshot: [String: String]?) {
        if let autohide = snapshot?["autohide"] {
            runDefaults(["write", "com.apple.dock", "autohide", "-bool", autohide])
        } else {
            runDefaults(["write", "com.apple.dock", "autohide", "-bool", "false"])
        }
        if let delay = snapshot?["autohide-delay"] {
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", delay])
        } else {
            runDefaults(["delete", "com.apple.dock", "autohide-delay"])
        }
        restartDock()
    }

    private func runDefaults(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    private func restartDock() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
