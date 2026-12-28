import AppKit
import Foundation
import QuickLookThumbnailing

public struct FolderPeekEntry: Identifiable, Equatable, Sendable {
    public var id: String { url.path }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let size: Int64
    public let dateModified: Date
    public let dateAdded: Date
    public let kindDescription: String
}

public enum FolderPeekError: Error, LocalizedError {
    case invalidURL
    case missing
    case notDirectory
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "This link is not a valid local folder URL."
        case .missing: return "This folder could not be found."
        case .notDirectory: return "This link does not point to a folder."
        case .permissionDenied: return "SidebarLocal cannot read this folder. Check Files & Folders permissions."
        }
    }
}

/// Enumerates and sorts folder contents, generates QuickLook thumbnails, and inspects Trash status.
public final class FolderPeekService: @unchecked Sendable {
    public static let shared = FolderPeekService()

    public init() {}

    public func listContents(
        of folderURL: URL,
        sortBy: FolderSortBy = .name,
        direction: SortDirection = .ascending
    ) throws -> [FolderPeekEntry] {
        guard folderURL.isFileURL else { throw FolderPeekError.invalidURL }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folderURL.path, isDirectory: &isDir) else {
            throw FolderPeekError.missing
        }
        guard isDir.boolValue else { throw FolderPeekError.notDirectory }

        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .addedToDirectoryDateKey,
            .localizedTypeDescriptionKey
        ]

        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw FolderPeekError.permissionDenied
        }

        let entries = urls.map { url -> FolderPeekEntry in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return FolderPeekEntry(
                url: url,
                name: url.lastPathComponent,
                isDirectory: values?.isDirectory ?? false,
                size: Int64(values?.fileSize ?? 0),
                dateModified: values?.contentModificationDate ?? .distantPast,
                dateAdded: values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast,
                kindDescription: values?.localizedTypeDescription ?? (values?.isDirectory == true ? "Folder" : "File")
            )
        }

        return sortEntries(entries, by: sortBy, direction: direction)
    }

    public func sortEntries(
        _ entries: [FolderPeekEntry],
        by sortBy: FolderSortBy,
        direction: SortDirection
    ) -> [FolderPeekEntry] {
        let sorted = entries.sorted { a, b in
            switch sortBy {
            case .name:
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .dateModified:
                return a.dateModified < b.dateModified
            case .dateAdded:
                return a.dateAdded < b.dateAdded
            case .size:
                return a.size < b.size
            case .kind:
                if a.isDirectory != b.isDirectory { return a.isDirectory && !b.isDirectory }
                return a.kindDescription.localizedStandardCompare(b.kindDescription) == .orderedAscending
            }
        }
        return direction == .ascending ? sorted : sorted.reversed()
    }

    public func thumbnail(for url: URL, size: CGSize = CGSize(width: 64, height: 64)) async -> NSImage {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: 2.0,
            representationTypes: .all
        )
        do {
            let rep = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            return rep.nsImage
        } catch {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
    }

    public func trashItemCount() -> Int {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        let items = (try? FileManager.default.contentsOfDirectory(atPath: trashURL.path)) ?? []
        return items.filter { $0 != ".DS_Store" }.count
    }

    public func emptyTrash() {
        let script = NSAppleScript(source: "tell application \"Finder\" to empty the trash")
        var err: NSDictionary?
        script?.executeAndReturnError(&err)
    }
}
