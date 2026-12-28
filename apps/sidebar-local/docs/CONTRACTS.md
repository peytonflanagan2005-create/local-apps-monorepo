# Sidebar Local — Contracts & Data Models

Derived from clean-room analysis of `/Users/peytonflanagan/Developer/sidebar-analysis/` (`strings/Sidebar.txt`, `symbols/Sidebar.txt`, `Sidebar.sdef`, `Metadata.appintents/extract.actionsdata`, and decompiled helpers in `decompiled/`). Items marked `[INFERRED]` represent clean-room design choices where internal binary layouts were not explicitly printed.

## 1. Bar Areas, Screens & Elements

- **Bar Areas (`BarArea`):** `start` (left / top on vertical bar), `default` (middle), `end` (right / bottom on vertical bar).
- **Element Kinds (`SidebarElementKind`):**
  - `application` (pinned or dynamically tracked running app, with per-app options: `customName`, `displayStyleOverride`, `customIconPath`, `alwaysShowOnAllScreens`, `hideWithoutBadge`, `showWhenRunningWithoutWindows`, `limitToActiveSpaces`, `neverShowPreviews`, `quitException`, `lockWindowPositions`, `showProfilesSeparately`, `hidden`)
  - `link` (pinned file or folder with `folderView`, `folderSorting`, `folderSortOrder`, `folderAction`)
  - `spacer` (`spacerType`: `empty` | `line`, `size`, `allScreens`, `screenID`, `keepsPlace`: `nextToItems` | `fixed`)
  - `stack` (user-created group of apps/links with `stackView`, `stackSorting`, `stackIconMode`, `openOnHover`)
  - `smartStack` (`minimized` | `needsAttention` | `recentlyClosed` | `recentlyUsed` | `withoutWindows`)
  - `widgetStack` (compact or expanded group of widgets: `volume`, `microphone`, `brightness`, `battery`, `weather`, `trash`, `wifi`, `bluetooth`, `darkMode`, `keepAwake`, `nightShift`)
  - Built-in fixed/unlockable items: `startMenu`, `trash`, `windowSwitcher`, `calendarButton`, `dateAndTime`, `collapseToggle`, `clearView`, `battery`, `weather`, `volume`, `microphone`, `brightness`, `systemControls`

## 2. Screen Styling & Theme Presets

- **Theme Presets (`ThemePreset`):**
  - `macOS` (`MacOSThemeStyle`) — Dock-like centered floating pill, icons only
  - `macOSBright` (`MacOSBrightThemeStyle`) — Light translucent Dock-like bar
  - `windows` (`WindowsThemeStyle`) — Full-width taskbar (`barAlignment`, `ungroupedLabeled` or `hybrid`, start menu + right-aligned widgets & clock)
  - `allTitles` (`AllTitlesThemeStyle`) — Every window shown ungrouped with window title
  - `verticalList` (`VerticalListThemeStyle`) — Left/right vertical edge bar with labeled rows
- **Per-Screen `ScreenStyle` (`style.*`):**
  - Geometry & Position: `screenPosition` (`bottom` | `left` | `right`), `barAlignment`, `barWidth`, `iconSize`, `minimumIconSize`, `dynamicIconSizeEnabled`, `iconMargin`, `applicationIconSpacing`, `cornerRadiusTop`, `screenSideOffset`, `alwaysUseMacOSStyleForLeftAndRightArea`, `applicationDisplayStyle` (`macOS` | `ungroupedLabeled` | `hybrid`)
  - Appearance: `backgroundMaterial`, `backgroundColor`, `backgroundBlurringRadius`, `foregroundColor`, `textForegroundColor`, `colorScheme`, `enableInsideStroke`, `insideStrokeColor`, `runningIndicatorShape`, `runningIndicatorSize`, `runningIndicatorSpacing`, `runningIndicatorForegroundColor`, `notificationBadgeSize`, `notificationTextSize`
  - Auto-Hide & Clear View: `autoHideMode` (`disabled` | `always` | `overlap`), `autoHidePeekVisiblePercentage`, `peekWhenAutoHidden`, `limitAutoHideActivationAreaToBar`, `animationAutoHide`, `animationAutoHideDuration`, `showSidebarInFullscreenWithCursor`, `enableClearView`, `clearViewDisplayMode`, `clearViewAction`, `clearViewStripePosition`
  - Hover & Previews: `animationIconHoverStyle`, `animationIconHoverSizeMagnify`, `animationIconHoverSizeScale`, `animationIconHoverDuration`, `previewLayout`, `previewWindowHeight`, `folderPeekActivateOnHover`, `folderPeekAction`
  - Widgets & Unlocking: `showLogo`, `showDateAndTime`, `use24hTimeFormat`, `showSeconds`, `showBattery`, `showWeather`, `showVolumeControl`, `showBrightnessControl`, `showMicrophoneControl`, `showTrashFolder`, `showCollapseToggle`, `sidebarSystemControls`, `widgetStackWidgets`, `unlock*FromRightActionArea`

## 3. Global Settings (`applications.*`, `behaviour.*`, `windowSnap.*`, `general.*`, `expert.*`)

- **Applications:** `applicationSwitchingMode` (`macOS` | `gnome` | `windows`), `secondClickAction` (`none` | `hide` | `minimize`), `secondClickTrigger` (`consecutiveClick` | `doubleClick`), `onlyOnActiveScreen`, `onlyOnActiveSpaces`, `onlyShowPinnedApplications`, `showApplicationsWithNoWindows`, `showFullscreenApps`, `showPreviews`, `showBigPreview`, `sortingMode` (`default` | `alphabetical` | `color` | `fixed` | `bySpace`), `inverseSort`
- **Behaviour:** `preventOverlapping` (`Bool`), `forceStrictOverlappingPrevention`, `preventOverlappingGap`, `autoHideShowDelay`, `autoHideHideDelay`, `previewWindowDelay`, `fullSizePreviewDelay`, `confirmBeforeEmptyingTrash`, `interactiveTrashIcon`, `liveAppIconsEnabled`, `hapticFeedback*`
- **Window Snap & Switcher:** `windowSnapEnabled`, `windowSnapQuadrantSnappingEnabled`, `windowSnapShowLayoutsWhileDragging`, `windowSnapOpenSwitcherAfterSnapping`, `windowSnapTitleBarDoubleClickMaximize`, `windowSwitcherEnabled`
- **General & Expert:** `individualStylingPerScreen`, `showIconInMenuBar`, `showInFinderContextMenu`, `showSidebarInMissionControl`, `allowScripting`, `allowScriptingChanges`, `launchAtLogin`

## 4. Persistence, Workspaces & Backups (`~/Library/Application Support/SidebarLocal/`)

- `state.json`: active workspace ID, `[Workspace]` (each holding pinned items, stacks, spacers, item areas, custom item options), global settings, shared style, and `[ScreenID: ScreenStyle]` map.
- `shortcuts.json`: global hotkeys & per-app launch shortcuts.
- `scripting-changes.json`: reversible change journal (`SettingsChangeRecord`) for AI/script edits.
- `backups/*.sidebarbackup`: timestamped JSON snapshots (`manual`, `autoUpdate`, `preRestore`, `preScriptingEdit`) deduplicated by content hash; restoring creates a fresh `preRestore` recovery backup first.

## 5. Out-of-Process Helpers & Automation

- **Dock Tile Helper (`SidebarLocalDockTileHelper`):** Receives plugin bundle paths via stdin, hosts each `NSDockTilePlugIn` in an offscreen `128x128` borderless `NSWindow`, renders bitmap frames, and emits JSON frame/badge/clear events on stdout after `READY`.
- **Finder Extension Bridge (`FinderSyncBridge`):** Uses shared `UserDefaults` (`finderExtension.pinnedItems`) and Darwin notifications (`at.sidebarlocal.finderExtension.changed` / `at.sidebarlocal.mainApp.syncedState`).
- **MCP Server (`SidebarLocalMCP` / `MCPServer`):** JSON-RPC 2.0 over stdio or `127.0.0.1:<port>/mcp/<token>`, implementing settings discovery/editing (`list_categories`, `search_settings`, `describe_settings`, `get_settings`, `set_settings`, `open_settings`), item/stack/workspace/theme/shortcut/backup management (`list_screens`, `get_overview`, `list_items`, `find_applications`, `add_item`, `move_item`, `set_item_area`, `pin_item`, `remove_item`, `hide_item`, `describe_item`, `set_item_options`, `create_stack`, `add_to_stack`, `remove_from_stack`, `delete_stack`, `set_widget_placement`, `collapse_bar`, `import_dock_apps`, `list_workspaces`, `manage_workspace`, `apply_theme`, `copy_style`, `reset_style`, `list_backups`, `create_backup`, `list_shortcuts`, `set_shortcut`, `list_changes`, `undo_last_change`, `undo_change`, `explain_sidebar`), with automatic backup before the first scripted mutation and per-change undo.
