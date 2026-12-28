# DockFolders Local — Architecture

Clean-room macOS implementation of a Dock folder manager inspired by the `DockFolders` architecture documented in `/Users/peytonflanagan/Developer/dockfolders-analysis/`.

## Target Stack
- **Language:** Swift 6 / Swift 5.9+ (Swift Package Manager executable target, macOS 14.0+)
- **UI:** SwiftUI + AppKit (`NSApplication`, `NSPanel`, `NSStatusItem`, `NSGlassEffectView` / `NSVisualEffectView` fallback)
- **System APIs:**
  - `ApplicationServices` (`AXUIElement`, `AXObserver`) + `CoreGraphics` (`CGEvent` tap) for Dock item hover/click/scroll detection
  - `LaunchServices` (`lsregister`) + `/usr/bin/iconutil` + `DistributedNotificationCenter` (`com.apple.dock.applicationshavechanged`) for Dock placeholder `.app` bundles
  - `QuickLookThumbnailing` for non-app file thumbnails
  - `Carbon` / `AppKit` for global keyboard shortcuts
  - `ServiceManagement` for Launch at Login

## Module Topology
1. **Models & Storage (`Sources/DockFoldersLocal/Models/`, `Sources/DockFoldersLocal/Storage/`)**
   - `FolderItem`, `DockFolder`, `FolderSettings`, `GestureMap`
   - `FolderStore` (JSON persistence in `~/Library/Application Support/DockFoldersLocal/folders.json` with atomic background writes)
   - `SettingsManager` (`UserDefaults` for global preferences)
2. **Placeholder Builder (`Sources/DockFoldersLocal/Placeholders/`)**
   - Generates `.app` placeholder bundles in `~/Library/Application Support/DockFoldersLocal/Placeholders/`
   - Renders composite folder icons (grid, stack, or custom image) -> `.icns` via `iconutil`
   - Registers bundle via `lsregister` and notifies Dock
3. **Dock Observer & Panel Manager (`Sources/DockFoldersLocal/Dock/`)**
   - `DockObserver`: Accessibility + `CGEvent` tap monitoring of Dock items (`AXApplicationDockItem`)
   - `PanelManager`: Floating `NSPanel` lifecycle, gesture dispatch (`hover`, `leftClick`, `rightClick`, `scrollUp`, `scrollDown`), spring-loading on drag-over-Dock
4. **UI (`Sources/DockFoldersLocal/UI/`)**
   - `MainWindowView`: Sidebar of folders, item grid/list editor, folder appearance & gesture settings, drag-to-Dock placeholder
   - `FolderPanelView`: Floating expanded folder popup (grid or list layout, pinned app, drag-to-remove)
   - `MenuBarController`: Optional menu bar icon (`hideMenuBarIcon`)
