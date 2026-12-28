import AppKit
import SwiftUI

public final class PanelSelectionState: ObservableObject {
    @Published public var selectedIndex: Int = 0
    public init() {}
}

public struct FolderPanelView: View {
    public let folder: DockFolder
    @ObservedObject public var selectionState: PanelSelectionState
    public let onOpenItem: (FolderItem) -> Void
    public let onOpenInFinder: () -> Void
    public let onClose: () -> Void

    public init(
        folder: DockFolder,
        selectionState: PanelSelectionState = PanelSelectionState(),
        onOpenItem: @escaping (FolderItem) -> Void,
        onOpenInFinder: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.folder = folder
        self.selectionState = selectionState
        self.onOpenItem = onOpenItem
        self.onOpenInFinder = onOpenInFinder
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(folder.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button(action: onOpenInFinder) {
                    Image(systemName: "folder")
                }
                .buttonStyle(.plain)
                .help("Show Placeholder in Finder")

                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            Divider()

            let items = folder.sortedApps()
            if items.isEmpty {
                Spacer()
                Text("No items in this folder")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                Spacer()
            } else if folder.settings.expandedLayoutStyle == .list {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                onOpenItem(item)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: FolderIconRenderer.resolveItemIcon(for: item, size: 28))
                                        .resizable()
                                        .frame(width: 28, height: 28)
                                    Text(item.displayName)
                                        .lineLimit(1)
                                    Spacer()
                                    if isItemRunning(item) {
                                        Circle()
                                            .fill(Color.accentColor)
                                            .frame(width: 6, height: 6)
                                            .help("Running")
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(idx == selectionState.selectedIndex ? Color.accentColor.opacity(0.25) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 12) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            Button {
                                onOpenItem(item)
                            } label: {
                                VStack(spacing: 4) {
                                    Image(nsImage: FolderIconRenderer.resolveItemIcon(for: item, size: 48))
                                        .resizable()
                                        .frame(width: 48, height: 48)
                                    Text(item.displayName)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Circle()
                                        .fill(isItemRunning(item) ? Color.primary.opacity(0.85) : Color.clear)
                                        .frame(width: 5, height: 5)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(idx == selectionState.selectedIndex ? Color.accentColor.opacity(0.25) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                if folder.settings.expandedTintEnabled {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: folder.settings.expandedTintColor.nsColor))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    Color(nsColor: folder.settings.expandedStrokeColor.nsColor),
                    lineWidth: folder.settings.expandedhasStroke ? folder.settings.expandedStrokeWidth : 0
                )
        )
    }

    private func isItemRunning(_ item: FolderItem) -> Bool {
        guard item.isApplication else { return false }
        let running = NSWorkspace.shared.runningApplications
        if let bundleID = item.bundleIdentifier,
           running.contains(where: { $0.bundleIdentifier == bundleID }) {
            return true
        }
        let targetPath = URL(fileURLWithPath: item.appPath).standardizedFileURL.path
        return running.contains { app in
            app.bundleURL?.standardizedFileURL.path == targetPath
        }
    }
}
