# Sidebar Local — Milestone Plan

- [x] **M0: Reconnaissance, Architecture & Contracts** (`docs/ARCHITECTURE.md`, `docs/CONTRACTS.md`)
- [x] **M1: SwiftPM Package, Core Models, Settings Registry & Persistence (`DataStore`, `Workspace`, `ConfigurationBackup`, `SettingsRegistry`)**
- [x] **M2: System Services (`PermissionService`, `DockService`, `ApplicationService`, `WindowService`, `SpaceOrderService`)**
- [x] **M3: Multi-Screen Bar UI, Auto-Hide, Collapsed Pill, Drag & Drop & Stacks (`BarView`, `BarCoordinator`, `FloatingPanel`)**
- [x] **M4: Live Previews, Folder Peek, Window Snapping & Window Switcher (`ScreenCaptureService`, `FolderPeekService`, `WindowSnapService`, `WindowSwitcherView`)**
- [x] **M5: Widgets, Media Adapter & System Controls (`WeatherService`, `CalendarService`, `BatteryService`, `SystemControlsService`, `MultimediaService`)**
- [x] **M6: Helpers, MCP Server, Shortcuts, Icon Designer, Upstream Update Sync & Settings UI (`SidebarLocalMCP`, `SidebarLocalDockTileHelper`, `HotKeyService`, `UpstreamUpdateService`, `SettingsWindowView`)**
- [x] **M7: Verification, Unit Tests & `.app` Bundle Packaging (`dist/SidebarLocal.app`)**

## Verification
```bash
cd /Users/peytonflanagan/Developer/sidebar-local
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift build --disable-sandbox && \
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache swift test --disable-sandbox && \
./scripts/package_app.sh
```
Result: All 10 tests in `SidebarCoreTests` passed (`0.063s`), and release bundle packaged at `dist/SidebarLocal.app`.

## Upstream Update Sync
- Tracked baseline: `2.3.2` (`/Users/peytonflanagan/Developer/sidebar-analysis/upstream-baseline.txt`)
- Feed: `https://download.sidebarapp.net/appcast.xml`
- Run `./scripts/sync_upstream_update.sh` (or use **Settings → Upstream Updates**) to download new upstream releases into `sidebar-analysis/releases/<version>/`, diff localization keys, Swift modules, setting IDs, and frameworks into `UPSTREAM_DELTA.md`, and run Ghidra headless decompilation on changed binaries.

## Intentionally Omitted
- `Sparkle` binary self-updater replacement of the app bundle (replaced with `UpstreamUpdateService` + `scripts/sync_upstream_update.sh` for source-level delta inspection)
- Commercial licensing / trial gating and remote crash/telemetry upload
