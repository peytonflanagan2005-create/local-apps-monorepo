import CryptoKit
import Foundation

/// Atomic JSON persistence for SidebarLocal state, shortcuts, change journal, and backups.
public final class DataStore: @unchecked Sendable {
    public let baseDirectory: URL
    public let backupsDirectory: URL
    private let queue = DispatchQueue(label: "at.sidebarlocal.datastore", qos: .utility)
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseDirectory = appSupport.appendingPathComponent("SidebarLocal", isDirectory: true)
        }
        self.backupsDirectory = self.baseDirectory.appendingPathComponent("backups", isDirectory: true)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: self.backupsDirectory, withIntermediateDirectories: true)
    }

    public var stateFileURL: URL { baseDirectory.appendingPathComponent("state.json") }
    public var shortcutsFileURL: URL { baseDirectory.appendingPathComponent("shortcuts.json") }
    public var changesFileURL: URL { baseDirectory.appendingPathComponent("scripting-changes.json") }

    // MARK: - State

    public func loadState() -> SidebarState {
        loadOrDefault(from: stateFileURL, defaultValue: SidebarState.defaultState(), preserveCorruptPrefix: "state")
    }

    public func saveState(_ state: SidebarState) throws {
        try saveAtomically(state, to: stateFileURL)
    }

    public func saveStateAsync(_ state: SidebarState) {
        queue.async { [weak self] in
            try? self?.saveAtomically(state, to: self?.stateFileURL ?? URL(fileURLWithPath: "/dev/null"))
        }
    }

    // MARK: - Shortcuts

    public func loadShortcuts() -> [ShortcutBinding] {
        loadOrDefault(from: shortcutsFileURL, defaultValue: Self.defaultShortcuts(), preserveCorruptPrefix: "shortcuts")
    }

    public func saveShortcuts(_ shortcuts: [ShortcutBinding]) throws {
        try saveAtomically(shortcuts, to: shortcutsFileURL)
    }

    public static func defaultShortcuts() -> [ShortcutBinding] {
        [
            ShortcutBinding(id: "bar.toggleCollapse", title: "Collapse / Expand Sidebar", group: "Sidebar"),
            ShortcutBinding(id: "bar.toggleVisibility", title: "Show / Hide Sidebar", group: "Sidebar"),
            ShortcutBinding(id: "windowSnap.leftHalf", title: "Snap Window Left Half", group: "Window Layouts"),
            ShortcutBinding(id: "windowSnap.rightHalf", title: "Snap Window Right Half", group: "Window Layouts"),
            ShortcutBinding(id: "windowSnap.topHalf", title: "Snap Window Top Half", group: "Window Layouts"),
            ShortcutBinding(id: "windowSnap.bottomHalf", title: "Snap Window Bottom Half", group: "Window Layouts"),
            ShortcutBinding(id: "windowSnap.maximize", title: "Maximize Active Window", group: "Window Layouts"),
            ShortcutBinding(id: "windowSnap.restore", title: "Restore Active Window", group: "Window Layouts"),
            ShortcutBinding(id: "windowSwitcher.open", title: "Open Window Switcher", group: "Window Switcher")
        ]
    }

    // MARK: - Change Journal

    public func loadChanges() -> [SettingsChangeRecord] {
        loadOrDefault(from: changesFileURL, defaultValue: [], preserveCorruptPrefix: "scripting-changes")
    }

    public func saveChanges(_ records: [SettingsChangeRecord]) throws {
        try saveAtomically(records, to: changesFileURL)
    }

    // MARK: - Configuration Backups

    public func listBackups() -> [ConfigurationBackup] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: backupsDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "sidebarbackup" }
            .compactMap { url -> ConfigurationBackup? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(ConfigurationBackup.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Creates a backup snapshot. Returns `(backup, createdNew: false)` if an identical content hash already exists for manual backups.
    @discardableResult
    public func createBackup(
        state: SidebarState,
        shortcuts: [ShortcutBinding],
        origin: BackupOrigin,
        note: String? = nil,
        deduplicate: Bool = true
    ) throws -> (backup: ConfigurationBackup, createdNew: Bool) {
        let payload = try encoder.encode(BackupFingerprintPayload(state: state, shortcuts: shortcuts))
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

        if deduplicate, let existing = listBackups().first(where: { $0.contentHash == digest }) {
            return (existing, false)
        }

        let backup = ConfigurationBackup(
            origin: origin,
            note: note,
            contentHash: digest,
            state: state,
            shortcuts: shortcuts
        )
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        let stamp = formatter.string(from: backup.createdAt).replacingOccurrences(of: ":", with: "-")
        let fileURL = backupsDirectory.appendingPathComponent("\(stamp)-\(backup.id.uuidString.prefix(8)).sidebarbackup")
        try saveAtomically(backup, to: fileURL)
        return (backup, true)
    }

    public func deleteBackup(id: UUID) throws {
        let urls = (try? FileManager.default.contentsOfDirectory(at: backupsDirectory, includingPropertiesForKeys: nil)) ?? []
        for url in urls where url.pathExtension == "sidebarbackup" {
            if let data = try? Data(contentsOf: url),
               let backup = try? decoder.decode(ConfigurationBackup.self, from: data),
               backup.id == id {
                try FileManager.default.removeItem(at: url)
                return
            }
        }
    }

    public func exportBackup(_ backup: ConfigurationBackup, to destinationURL: URL) throws {
        try saveAtomically(backup, to: destinationURL)
    }

    public func importBackup(from sourceURL: URL) throws -> ConfigurationBackup {
        let data = try Data(contentsOf: sourceURL)
        return try decoder.decode(ConfigurationBackup.self, from: data)
    }

    // MARK: - Helpers

    private struct BackupFingerprintPayload: Codable {
        let state: SidebarState
        let shortcuts: [ShortcutBinding]
    }

    private func loadOrDefault<T: Decodable>(from url: URL, defaultValue: T, preserveCorruptPrefix: String) -> T {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return defaultValue
        }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(T.self, from: data)
        } catch {
            let backupName = "\(preserveCorruptPrefix).unreadable-\(Int(Date().timeIntervalSince1970)).json"
            let corruptURL = baseDirectory.appendingPathComponent(backupName)
            try? FileManager.default.moveItem(at: url, to: corruptURL)
            return defaultValue
        }
    }

    private func saveAtomically<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try encoder.encode(value)
        try data.write(to: url, options: [.atomic])
    }
}
