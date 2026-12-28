# Local Apps Monorepo

Unified public monorepo for Peyton Flanagan's self-updating macOS apps and Zotero plugin release manifests.

## Structure

- **`apps/sidebar-local/`** — Clean-room Swift macOS Dock replacement, window manager, and widget bar (`SidebarLocal`), featuring:
  - Continuous `DockFoldersLocal` `folders.json` live sync and Stack running-app deduplication
  - `GitHubReleaseUpdaterService` (`sidebar-v*` releases from this monorepo)
  - `UpstreamUpdateService` + `scripts/sync_upstream_update.sh` (Sparkle appcast polling + automated headless Ghidra decompilation of updated upstream binaries)
- **`apps/dockfolders-local/`** — Clean-room macOS Dock folder placeholder manager (`DockFoldersLocal`), featuring:
  - `GitHubUpdaterService` (`dockfolders-v*` releases from this monorepo)
- **`packages/zotero-plugins/`** — Zotero XPI releases (`Research-Map`, `Quote-to-Word`) and auto-update JSON manifests (`update.json`, `quote-to-word-update.json`).
- **`.github/workflows/`** — Automated CI (`ci.yml`) and tag-triggered GitHub Release builders (`release-dockfolders.yml`, `release-sidebar.yml`).

## Release & Auto-Update Workflow

Each app uses a dedicated tag prefix so multiple apps in the monorepo never collide on `/releases/latest`:

| Project | Tag Prefix | Release Asset | Manifest / Feed |
| :--- | :--- | :--- | :--- |
| **SidebarLocal** | `sidebar-v*` | `SidebarLocal.app.zip` | GitHub Releases API (`sidebar-v*`) + Sparkle upstream watcher |
| **DockFoldersLocal** | `dockfolders-v*` | `DockFoldersLocal.app.zip` | GitHub Releases API (`dockfolders-v*`) |
| **Zotero Plugins** | `main` branch | `.xpi` files | `packages/zotero-plugins/*.json` |

### Publish a new release
```bash
./scripts/release.sh sidebar 1.0.1
./scripts/release.sh dockfolders 1.0.12
```

### Update Zotero XPI hashes
```bash
python3 scripts/update_zotero_manifests.py
```
