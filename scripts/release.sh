#!/usr/bin/env bash
set -euo pipefail

# Packages, tags, and pushes a release for either dockfolders or sidebar,
# triggering the GitHub Actions release workflow for self-updating apps.

if [ $# -lt 2 ]; then
  echo "Usage: $0 <dockfolders|sidebar> <semver>"
  echo "Example: $0 sidebar 1.0.1"
  exit 1
fi

APP="$1"
VER="$2"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

case "$APP" in
  dockfolders)
    TAG="dockfolders-v$VER"
    APP_DIR="apps/dockfolders-local"
    ;;
  sidebar)
    TAG="sidebar-v$VER"
    APP_DIR="apps/sidebar-local"
    ;;
  *)
    echo "Unknown app: $APP (expected dockfolders or sidebar)"
    exit 1
    ;;
esac

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}"
(cd "$APP_DIR" && swift test --disable-sandbox)

git tag -a "$TAG" -m "Release $APP $VER"
git push origin main
git push origin "$TAG"
echo "Pushed tag $TAG. GitHub Actions will build and publish the release."
