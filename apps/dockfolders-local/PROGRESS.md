# DockFolders Local — Milestone Plan

- [x] **M0: Project Scaffold & Test Runner** (`swift build --disable-sandbox && swift test --disable-sandbox`)
- [x] **M1: Core Data Models & Local Storage (`FolderStore`, `SettingsManager`)** (`FolderStoreTests`: round-trip persistence, corrupt-file backup, `SettingsManager` persistence)
- [x] **M2: Placeholder `.app` Builder & Icon Renderer** (`PlaceholderBuilderTests`: composite icon rendering, ImageIO `.icns`, `.app` bundle creation)
- [x] **M3: Dock Observer & Floating Folder Panel (`DockObserver`, `PanelManager`, `FolderPanelView`)**
- [x] **M4: Main Configuration Window & Menu Bar (`MainWindowView`, `AppDelegate`)**
- [x] **M5: Secondary Features (`InstantScanner`, `HotKeyManager`, `PoofAnimator`)** (`ServicesTests`)

## Verification
```bash
cd /Users/peytonflanagan/Developer/dockfolders-local
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift build --disable-sandbox && \
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift test --disable-sandbox
```
Result: `Build complete!` and `Test run with 7 tests in 0 suites passed after 0.188 seconds.`

## Gaps & Next Steps
- **App Bundle Packaging:** Currently built as a SwiftPM executable (`DockFoldersLocal`); wrapping it in a `.app` bundle with `Info.plist` will allow launching directly from Finder/Applications and persisting Accessibility permissions cleanly across rebuilds.
- **Per-Folder Gesture Overrides UI & Custom Static Icon Picker:** Model fields (`gestureOverrides`, `staticIconData`, `pinnedAppBundleID`) are implemented in `DockFoldersCore`; per-folder override controls can be added to `FolderDetailView` as needed.
- **Intentionally Omitted:** Sparkle auto-updater and trial/license gating (not needed for a local personal build).
