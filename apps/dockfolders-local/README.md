# DockFoldersLocal

A native macOS (14.0+) Dock folder manager written in Swift (SwiftUI + AppKit). Group apps, files, and folders into Dock placeholder bundles with customizable composite icons, grid/list popups, Instants presets, global hotkeys, and Dock gesture triggers.

## Features
- **Dock Placeholder Bundles:** Generates lightweight `.app` placeholders in `~/Library/Application Support/DockFoldersLocal/Placeholders/` with composite `2x2` / `3x3` dynamic grid, stack, or custom static icons (`.icns` via `ImageIO`) registered with LaunchServices.
- **Floating Folder Popup:** Non-activating `NSPanel` popup in Grid or List layout, with outside-click dismissal and pinned-app launch.
- **Dock Gestures:** `AXUIElement` + `CGEvent` tap observer (`DockObserver`) supporting `leftClick`, `rightClick`, `hover`, `scrollUp`, and `scrollDown` (global defaults or per-folder overrides).
- **Instants:** Scans `/Applications` and `/System/Applications` by `LSApplicationCategoryType` to create ready-made folders in one click.
- **Global Hotkeys & Menu Bar:** Carbon `RegisterEventHotKey` (`⌘⇧1–9`) for enabled folders and an optional menu bar status item.
- **Local JSON Persistence:** Atomic background saves to `~/Library/Application Support/DockFoldersLocal/folders.json` with automatic backup on corrupt files.

## Build & Test
```bash
swift build
swift test
```

## Package as `.app` Bundle
```bash
chmod +x scripts/package_app.sh
./scripts/package_app.sh
open dist/DockFoldersLocal.app
```

> **Note:** On first launch, grant Accessibility permission in **System Settings → Privacy & Security → Accessibility** so `DockObserver` can detect clicks and hovers on Dock icons.
