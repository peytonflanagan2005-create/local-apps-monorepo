# Sidebar Local — Architecture

Clean-room macOS implementation of a customizable Dock replacement, window manager, and bar widget host inspired by the `Sidebar` architecture documented in `/Users/peytonflanagan/Developer/sidebar-analysis/`.

## Target Stack
- **Language:** Swift 5.9+ (Swift Package Manager multi-target workspace, macOS 13.0+)
- **UI:** SwiftUI + AppKit (`NSApplication`, `NSWindow` / `NSPanel`, `NSStatusItem`, `NSVisualEffectView`)
- **System & Windowing APIs:**
  - `ApplicationServices` (`AXUIElement`, `AXObserver`) + `CoreGraphics` (`CGWindowListCopyWindowInfo`, `CGEvent`) + dynamic `SkyLight` space lookup fallback for window enumeration, switching, overlap prevention, and window snapping
  - `ScreenCaptureKit` (`SCScreenshotManager` / `CGWindowListCreateImage` fallback) for live window thumbnails and full-size previews
  - `QuickLookThumbnailing` for Folder Peek file thumbnails
  - `Carbon` (`RegisterEventHotKey`) for global shortcuts
  - `EventKit` (Calendar & Reminders), `CoreLocation`, `CoreAudio`, `CoreWLAN`, `IOKit` (Battery + Keep Awake assertion), `ServiceManagement`
  - `DistributedNotificationCenter` + `CFNotificationCenterGetDarwinNotifyCenter` for `FinderSync` bridge & helper coordination

## Module Topology
1. **`SidebarCore` (`Sources/SidebarCore/`)** — Testable core models, persistence, system services, and automation engine:
   - `Models/`: `SidebarElement`, `BarArea`, `ScreenStyle`, `ThemePreset`, `GlobalSettings`, `Workspace`, `ConfigurationBackup`, `ShortcutBinding`, `SnapLayout`
   - `Storage/`: `DataStore` (atomic JSON persistence in `~/Library/Application Support/SidebarLocal/` with corrupt-file preservation and backup snapshots)
   - `Settings/`: `SettingsRegistry` (typed catalog of `style.*`, `applications.*`, `behaviour.*`, `windowSnap.*`, `general.*`, `expert.*` settings with plain-text search, describe, get/set, and undo journal)
   - `Services/`:
     - `PermissionService`, `DockService`, `ApplicationService`, `WindowService`, `SpaceOrderService`
     - `ScreenCaptureService`, `WindowSnapService`, `HotKeyService`, `FolderPeekService`
     - `WeatherService`, `CalendarService`, `BatteryService`, `SystemControlsService`, `MultimediaService`
     - `FinderSyncBridge`, `DockTileHostClient`
   - `Scripting/`: `MCPServer` (JSON-RPC 2.0 MCP tool engine over stdio or localhost HTTP, gated by opt-in scripting toggles and automatic pre-edit backup)
2. **`SidebarLocal` (`Sources/SidebarLocal/`)** — Main menu-bar & multi-screen bar application:
   - `App/`: `AppDelegate`, `BarCoordinator` (multi-screen bar lifecycle, auto-hide edge watchers, collapsed pill, status menu, URL scheme)
   - `Bar/`: `BarWindow`, `BarView`, `BarItemView`, `CollapsedBarWindow`, `BarTouchCatcherWindow`, `IconMagnificationTracker`
   - `Popovers/`: `PreviewPopoverController`, `FolderPeekView`, `StartMenuView`, `CalendarPopupView`, `WeatherPopupView`, `SystemControlsPopupView`, `BatteryPopupView`, `MultimediaPopupView`
   - `Windows/`: `WindowSwitcherWindow`, `SnapOverlayWindow`, `IconDesignerView`, `SettingsWindow`
3. **`SidebarLocalMCP` (`Sources/SidebarLocalMCP/`)** — Standalone stdio / `--http` MCP server CLI forwarding requests to `SidebarLocal` (or operating against shared state when invoked standalone).
4. **`SidebarLocalDockTileHelper` (`Sources/SidebarLocalDockTileHelper/`)** — Offscreen `NSDockTilePlugIn` host capturing bitmap frames and streaming PNG frames + badge updates over stdout.

## Intentionally Omitted
- `Sparkle` auto-updater (`SUFeedURL`, `Autoupdate`, `Updater`, `Downloader`, `Installer`)
- Commercial licensing / trial / remote crash & telemetry upload (`LicensingService`, `PLCrashReporter`, `SwiftyBeaver` remote sink)
