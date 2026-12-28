import Foundation

/// Imports and continuously synchronizes folder definitions from `DockFoldersLocal`
/// (`~/Library/Application Support/DockFoldersLocal/folders.json`) into `SidebarLocal` Stacks.
public final class DockFoldersImportService: @unchecked Sendable {
    public static let shared = DockFoldersImportService()

    private var directorySource: DispatchSourceFileSystemObject?
    private var dirFD: Int32 = -1
    private var debounceWorkItem: DispatchWorkItem?
    private let watchQueue = DispatchQueue(label: "at.sidebarlocal.dockfolders.watch", qos: .utility)

    public init() {}

    public static var defaultFoldersURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("DockFoldersLocal", isDirectory: true)
            .appendingPathComponent("folders.json")
    }

    public struct ExternalFolderItem: Codable, Sendable {
        public let id: UUID
        public let bundleIdentifier: String?
        public let displayName: String
        public let appPath: String
        public let isApplication: Bool
        public let iconData: Data?
    }

    public struct ExternalFolderSettings: Codable, Sendable {
        public let expandedLayoutStyle: String?
        public let iconMode: String?
        public let staticIconData: Data?
        public let pinnedAppEnabled: Bool?
        public let pinnedAppBundleID: String?
    }

    public struct ExternalDockFolder: Codable, Sendable {
        public let id: UUID
        public let name: String
        public let apps: [ExternalFolderItem]
        public let settings: ExternalFolderSettings?
    }

    public func readFolders(from url: URL = DockFoldersImportService.defaultFoldersURL) throws -> [ExternalDockFolder] {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ExternalDockFolder].self, from: data)
    }

    public func convertFoldersToElements(
        _ folders: [ExternalDockFolder],
        iconsDirectory: URL? = nil
    ) -> [SidebarElement] {
        var elements: [SidebarElement] = []
        for folder in folders {
            let folderTag = "dockfolders:\(folder.id.uuidString)"
            var childIDs: [UUID] = []
            for item in folder.apps {
                let kind: SidebarElementKind = item.isApplication ? .application : .link
                let child = SidebarElement(
                    kind: kind,
                    title: item.displayName,
                    bundleIdentifier: item.bundleIdentifier,
                    path: item.appPath,
                    externalSourceID: "\(folderTag):item:\(item.id.uuidString)"
                )
                childIDs.append(child.id)
                elements.append(child)
            }

            var customIconPath: String?
            if let iconData = folder.settings?.staticIconData,
               let iconsDirectory,
               folder.settings?.iconMode == "staticIcon" {
                try? FileManager.default.createDirectory(at: iconsDirectory, withIntermediateDirectories: true)
                let iconURL = iconsDirectory.appendingPathComponent("dockfolder-\(folder.id.uuidString).png")
                if (try? iconData.write(to: iconURL, options: .atomic)) != nil {
                    customIconPath = iconURL.path
                }
            }

            let stackView: StackViewStyle = folder.settings?.expandedLayoutStyle == "list" ? .list : .grid
            let iconMode: StackIconMode = folder.settings?.iconMode == "stack" ? .stack : .grid
            let pinnedApp = (folder.settings?.pinnedAppEnabled == true) ? folder.settings?.pinnedAppBundleID : nil
            let stack = SidebarElement(
                kind: .stack,
                title: folder.name,
                stackChildIDs: childIDs,
                appOptions: AppItemOptions(customIconPath: customIconPath),
                stackOptions: StackItemOptions(
                    stackView: stackView,
                    stackIconMode: iconMode,
                    openOnHover: false,
                    showName: true,
                    pinnedAppBundleID: pinnedApp
                ),
                externalSourceID: folderTag
            )
            elements.append(stack)
        }
        return elements
    }

    /// Reconciles `folders` into `existingElements` without duplicating previously synced Stacks
    /// or disturbing manual SidebarLocal elements, while preserving area overrides for synced Stacks.
    public func reconcileFolders(
        _ folders: [ExternalDockFolder],
        into existingElements: [SidebarElement],
        iconsDirectory: URL? = nil
    ) -> [SidebarElement] {
        var areaByFolderTag: [String: (BarArea, [String: BarArea])] = [:]
        for el in existingElements {
            if let tag = el.externalSourceID, el.kind == .stack {
                areaByFolderTag[tag] = (el.area, el.areaByScreen)
            }
        }

        let manualElements = existingElements.filter { !($0.externalSourceID?.hasPrefix("dockfolders:") ?? false) }
        var syncedElements = convertFoldersToElements(folders, iconsDirectory: iconsDirectory)
        for idx in syncedElements.indices where syncedElements[idx].kind == .stack {
            if let tag = syncedElements[idx].externalSourceID, let savedArea = areaByFolderTag[tag] {
                syncedElements[idx].area = savedArea.0
                syncedElements[idx].areaByScreen = savedArea.1
            }
        }
        return manualElements + syncedElements
    }

    /// Watches the parent `DockFoldersLocal` directory for atomic writes to `folders.json`.
    public func startWatching(
        fileURL: URL = DockFoldersImportService.defaultFoldersURL,
        onChange: @escaping @Sendable () -> Void
    ) {
        stopWatching()
        let dirURL = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let fd = open(dirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        dirFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib],
            queue: watchQueue
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceWorkItem?.cancel()
            let item = DispatchWorkItem {
                DispatchQueue.main.async {
                    onChange()
                }
            }
            self.debounceWorkItem = item
            self.watchQueue.asyncAfter(deadline: .now() + 0.35, execute: item)
        }
        source.setCancelHandler { [weak self] in
            if let fd = self?.dirFD, fd >= 0 {
                close(fd)
                self?.dirFD = -1
            }
        }
        directorySource = source
        source.resume()
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        directorySource?.cancel()
        directorySource = nil
    }
}
