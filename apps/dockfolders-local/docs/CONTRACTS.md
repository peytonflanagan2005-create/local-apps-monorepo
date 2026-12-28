# DockFolders Local — Contracts & Data Models

Every contract below is derived from clean-room inspection of `/Users/peytonflanagan/Developer/dockfolders-analysis/strings/DockFolders.txt` and `info.txt`. Items marked `[INFERRED]` are architectural inferences where exact field types were not explicitly printed.

## 1. Data Models (`strings/DockFolders.txt` lines 1–65, 172–180)

### `FolderItem` (observed symbol `_TtC11DockFolders9FolderApp`)
- `id`: `UUID` `[INFERRED]`
- `bundleIdentifier`: `String?`
- `displayName`: `String`
- `appPath`: `String` (filesystem path to `.app`, folder, file, or shortcut)
- `isApplication`: `Bool`
- `dateAdded`: `Date`
- `iconData`: `Data?` (cached PNG/TIFF icon bytes)

### `DockFolder` (observed symbol `_TtC11DockFolders10DockFolder`)
- `id`: `UUID` `[INFERRED]`
- `name`: `String`
- `apps`: `[FolderItem]`
- `settings`: `FolderSettings`
- `placeholderBundleID`: `String` (format `com.dockfolderslocal.placeholder.<uuid>`)
- `placeholderAppPath`: `String?`
- `iconVersion`: `Int`

### `FolderSettings` (observed keys lines 8–42)
- **Icon:** `iconMode` (`dynamic` | `stack` | `staticIcon`), `iconGrid`, `iconBackground`, `customBackgroundData`, `staticIconData`, `staticIconScale`, `staticIconOffsetX`, `staticIconOffsetY`, `iconBackgroundColor`, `iconTextColor`, `iconStroke`, `iconStrokeColor`, `iconStrokeWidth`, `iconTintEnabled`, `iconTintColor`, `syncColor`
- **Expanded Panel:** `expandedTintEnabled`, `expandedTintColor`, `expandedBackgroundStyle`, `expandedBackgroundColor`, `expandedhasStroke`, `expandedStrokeColor`, `expandedStrokeWidth`, `expandedLayoutStyle` (`grid` | `list` `[INFERRED]`), `contentsSortOrder`
- **Pinned App & Shortcuts:** `pinnedAppEnabled`, `pinnedAppBundleID`, `keyboardShortcutEnabled`
- **Gestures:** `useGlobalGestures`, `gestureOverrides`

### `GestureMap` (observed keys lines 54–65)
- **Triggers:** `hover`, `unhover`, `leftClick`, `rightClick`, `scrollUp`, `scrollDown`
- **Actions:** `openPinnedApp`, `nothing`, `toggle`, `expand`, `collapse`, `openInFinder`

## 2. Global Settings (`UserDefaults`, `strings/DockFolders.txt` lines 314–322)
- `universal.panelPresentationMode`
- `universal.hideMenuBarIcon` (`Bool`)
- `universal.defaultIconMode`
- `universal.defaultIconGrid`
- `universal.defaultIconBackground`
- `universal.defaultPanelStyle`
- `universal.animationSpeed`
- `universal.gestureMap`
- `universal.expandedFolderStyle`

## 3. Persistence (`FolderStore.swift`, `strings/DockFolders.txt` lines 352–361)
- Stores `[DockFolder]` as JSON on a serial background `DispatchQueue` (`FolderStore.save`).
- On decode failure, preserves the corrupt file with a `folders.unreadable-<timestamp>` suffix rather than overwriting it.

## 4. Placeholder `.app` Bundle (`FolderCreationService.swift`, `strings/DockFolders.txt` lines 280–298, 349)
- Output root: `~/Library/Application Support/DockFoldersLocal/Placeholders/<FolderName>-<id>.app`
- `Contents/MacOS/DockFolderPlaceholder`:
  ```bash
  #!/bin/bash
  # DockFolders placeholder
  exit 0
  ```
- `Contents/Info.plist` keys: `CFBundleExecutable`, `CFBundleIdentifier`, `CFBundleDisplayName`, `CFBundleIconFile`, `CFBundlePackageType` (`APPL`), `LSBackgroundOnly` (`true`), `NSHighResolutionCapable` (`true`).
- `Contents/Resources/AppIcon.icns`: generated via `/usr/bin/iconutil -c icns` from `.iconset` PNGs (`16x16@2x`, `32x32@2x`, `128x128`, `128x128@2x`, `256x256`, `256x256@2x`, `512x512`, `512x512@2x`).
- Dock refresh: register with `/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister` and post `com.apple.dock.applicationshavechanged` via `DistributedNotificationCenter`.

## 5. Dock Observation (`DockObserver`, `strings/DockFolders.txt` lines 154–169)
- Requires macOS Accessibility permission (`AXIsProcessTrusted`).
- Attaches `AXObserver` to the running Dock process (`com.apple.dock`), inspecting `AXApplicationDockItem` children.
- Installs a `CGEvent` tap for mouse move/click/scroll over Dock item bounds and maps matching `placeholderBundleID` / `placeholderAppPath` items to `PanelManager` actions.
