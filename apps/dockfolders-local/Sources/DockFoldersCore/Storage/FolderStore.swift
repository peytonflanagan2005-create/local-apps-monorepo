import Foundation

public final class FolderStore: ObservableObject {
    @Published public private(set) var folders: [DockFolder] = []

    public let saveURL: URL
    private let saveQueue = DispatchQueue(label: "DockFoldersLocal.FolderStore.save", qos: .utility)
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(saveURL: URL? = nil) {
        if let saveURL {
            self.saveURL = saveURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.saveURL = appSupport
                .appendingPathComponent("DockFoldersLocal", isDirectory: true)
                .appendingPathComponent("folders.json")
        }

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        load()
    }

    public func load() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: saveURL.path) else {
            folders = []
            return
        }

        do {
            let data = try Data(contentsOf: saveURL)
            folders = try decoder.decode([DockFolder].self, from: data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let backupURL = saveURL.deletingLastPathComponent()
                .appendingPathComponent("folders.unreadable-\(stamp).json")
            try? fm.moveItem(at: saveURL, to: backupURL)
            folders = []
        }
    }

    public func save(synchronous: Bool = false) {
        let snapshot = folders
        let targetURL = saveURL
        let enc = encoder

        let work = {
            do {
                let dir = targetURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try enc.encode(snapshot)
                try data.write(to: targetURL, options: [.atomic])
            } catch {
                NSLog("[FolderStore] Background file write failed: %@", error.localizedDescription)
            }
        }

        if synchronous {
            saveQueue.sync(execute: work)
        } else {
            saveQueue.async(execute: work)
        }
    }

    @discardableResult
    public func createFolder(name: String, apps: [FolderItem] = [], settings: FolderSettings = FolderSettings()) -> DockFolder {
        let folder = DockFolder(name: name, apps: apps, settings: settings)
        folders.append(folder)
        save()
        return folder
    }

    public func updateFolder(_ folder: DockFolder) {
        guard let idx = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[idx] = folder
        save()
    }

    public func deleteFolder(id: UUID) {
        folders.removeAll { $0.id == id }
        save()
    }

    public func addItem(_ item: FolderItem, toFolderID folderID: UUID) {
        guard let idx = folders.firstIndex(where: { $0.id == folderID }) else { return }
        if !folders[idx].apps.contains(where: { $0.appPath == item.appPath }) {
            folders[idx].apps.append(item)
            folders[idx].iconVersion += 1
            save()
        }
    }

    public func removeItem(id itemID: UUID, fromFolderID folderID: UUID) {
        guard let idx = folders.firstIndex(where: { $0.id == folderID }) else { return }
        folders[idx].apps.removeAll { $0.id == itemID }
        folders[idx].iconVersion += 1
        save()
    }
}
