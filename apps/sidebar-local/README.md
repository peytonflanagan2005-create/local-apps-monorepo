# SidebarLocal

A clean-room macOS (13.0+) Dock replacement, multi-screen taskbar, window manager, and widget bar written in Swift (SwiftUI + AppKit).

## Features
- **Multi-Screen Bar & Themes:** Attach to bottom, left, or right screen edges with 5 theme presets (`macOS`, `macOSBright`, `windows`, `allTitles`, `verticalList`), per-screen or unified styling, dynamic/full/custom bar width, auto-hide edge triggers, and collapse-to-pill toggle.
- **Application & Window Management:** Pinned + running app tracking, Dock badge reading (`AXStatusLabel`), macOS/GNOME/Windows click switching, live `ScreenCaptureKit` window hover previews with close/minimize/zoom buttons, Clear View desktop reveal, overlap prevention, window snapping (halves, quarters, thirds, maximize, restore), and a searchable Window Switcher.
- **Folders, Stacks & Icon Designer:** Drag-and-drop file/app pinning, QuickLook-powered Folder Peek popovers, custom app/link stacks, and SF Symbol / custom image Icon Designer.
- **Built-In Widgets & System Controls:** Start Menu app launcher with power actions, Open-Meteo Weather widget, `EventKit` Calendar & Reminders popup with quick-add, Battery monitor, CoreAudio volume & output device switcher, Display Brightness slider, Wi-Fi/Dark Mode/Keep Awake toggles, Apple Music/Spotify media controls, and interactive Trash.
- **Workspaces, Backups, Hotkeys & MCP Automation:** Multi-workspace setups, deduplicated `.sidebarbackup` snapshots with recovery backups, Carbon global shortcuts, `SidebarLocalDockTileHelper` (`NSDockTilePlugIn` host), and `SidebarLocalMCP` (stdio + localhost Streamable HTTP JSON-RPC server with per-change undo).
- **Upstream Update Watcher & Diff Pipeline:** Polls Sidebar's Sparkle appcast (`https://download.sidebarapp.net/appcast.xml`) in **Settings → Upstream Updates** or via `./scripts/sync_upstream_update.sh`, stages new releases into `~/Developer/sidebar-analysis/releases/<version>/`, computes an `UPSTREAM_DELTA.md` diff (new localization keys, Swift modules, setting IDs, frameworks), and runs Ghidra headless decompilation on updated binaries so new features can be ported into `SidebarLocal`.

## Build & Test
```bash
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift build --disable-sandbox
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift test --disable-sandbox
```

## Package `.app` Bundle
```bash
chmod +x scripts/package_app.sh
./scripts/package_app.sh
open dist/SidebarLocal.app
```
