#!/usr/bin/env bash
set -euo pipefail

# Fetches an upstream Sidebar release from Sparkle appcast (or local DMG),
# unpacks Sidebar.app into ~/Developer/sidebar-analysis/releases/<version>/,
# thins all arm64 Mach-O binaries, detects changed/added binaries via SHA-256,
# diffs against the baseline into UPSTREAM_DELTA.md, and automatically runs
# headless Ghidra decompilation on every changed or newly added binary.

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

ANALYSIS_ROOT="${ANALYSIS_ROOT:-/Users/peytonflanagan/Developer/sidebar-analysis}"
APPCAST_URL="${APPCAST_URL:-https://download.sidebarapp.net/appcast.xml}"
BASELINE_FILE="$ANALYSIS_ROOT/upstream-baseline.txt"
BASELINE_VERSION="2.3.2"
if [ -f "$BASELINE_FILE" ]; then
  BASELINE_VERSION="$(tr -d '[:space:]' < "$BASELINE_FILE")"
fi

DOWNLOAD_URL=""
TARGET_VERSION=""
LOCAL_DMG=""
SKIP_GHIDRA=0
FORCE_ALL_GHIDRA=0

while [ $# -gt 0 ]; do
  case "$1" in
    --url) DOWNLOAD_URL="$2"; shift 2 ;;
    --version) TARGET_VERSION="$2"; shift 2 ;;
    --dmg) LOCAL_DMG="$2"; shift 2 ;;
    --skip-ghidra) SKIP_GHIDRA=1; shift ;;
    --force-all-ghidra) FORCE_ALL_GHIDRA=1; shift ;;
    *) echo "Unknown arg: $1"; exit 1 ;;
  esac
done

if [ -z "$LOCAL_DMG" ] && [ -z "$DOWNLOAD_URL" ]; then
  echo "Fetching appcast from $APPCAST_URL..."
  APPCAST_XML="$(curl -fsSL "$APPCAST_URL")"
  PARSED="$(python3 -c '
import sys, xml.etree.ElementTree as ET
root = ET.fromstring(sys.stdin.read())
ns = {"sparkle": "http://www.andymatuschak.org/xml-namespaces/sparkle"}
for item in root.findall("./channel/item"):
    enc = item.find("enclosure")
    if enc is None:
        continue
    url = enc.attrib.get("url", "")
    ver = enc.attrib.get("{http://www.andymatuschak.org/xml-namespaces/sparkle}shortVersionString") or enc.attrib.get("shortVersionString") or ""
    if not ver:
        el = item.find("sparkle:shortVersionString", ns)
        ver = el.text.strip() if el is not None and el.text else ""
    if url and ver:
        print(f"{ver}\t{url}")
        break
' <<< "$APPCAST_XML")"
  TARGET_VERSION="$(echo "$PARSED" | cut -f1)"
  DOWNLOAD_URL="$(echo "$PARSED" | cut -f2)"
fi

if [ -z "$TARGET_VERSION" ]; then
  TARGET_VERSION="latest"
fi

REL_DIR="$ANALYSIS_ROOT/releases/$TARGET_VERSION"
mkdir -p "$REL_DIR/bin-arm64" "$REL_DIR/strings" "$REL_DIR/symbols" "$REL_DIR/decompiled"

if [ -n "$LOCAL_DMG" ]; then
  DMG_PATH="$LOCAL_DMG"
else
  DMG_PATH="$REL_DIR/Sidebar-$TARGET_VERSION.dmg"
  echo "Downloading $DOWNLOAD_URL -> $DMG_PATH"
  curl -fsSL "$DOWNLOAD_URL" -o "$DMG_PATH"
fi

MNT_DIR="/tmp/sidebar-upstream-mnt-$TARGET_VERSION"
mkdir -p "$MNT_DIR"
trap 'hdiutil detach "$MNT_DIR" -quiet 2>/dev/null || true' EXIT

hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$MNT_DIR" -quiet
rm -rf "$REL_DIR/Sidebar.app"
cp -R "$MNT_DIR/Sidebar.app" "$REL_DIR/Sidebar.app"
hdiutil detach "$MNT_DIR" -quiet

APP="$REL_DIR/Sidebar.app/Contents"
plutil -p "$APP/Info.plist" > "$REL_DIR/info.txt"
plutil -p "$APP/Resources/en.lproj/Localizable.strings" > "$REL_DIR/Localizable.txt" || true

# Thin all Mach-O binaries in Sidebar.app to arm64 and extract frameworks/strings/symbols
: > "$REL_DIR/frameworks.txt"
python3 - <<PYEOF
import os, pathlib, subprocess

app = pathlib.Path("$APP")
rel = pathlib.Path("$REL_DIR")
bin_dir = rel / "bin-arm64"
str_dir = rel / "strings"
sym_dir = rel / "symbols"

name_map = {
    "Sidebar": "Sidebar",
    "Sidebar Finder Extension": "SidebarFinderExtension",
    "LaunchAtLoginHelper": "LaunchAtLoginHelper",
    "sidebar-mcp": "sidebar-mcp",
    "Sidebar Dock Tile Helper": "SidebarDockTileHelper",
    "Sidebar Mission Control Helper": "SidebarMissionControlHelper",
    "Sidebar Focus Helper": "SidebarFocusHelper",
    "MediaRemoteAdapter": "MediaRemoteAdapter",
    "Sparkle": "Sparkle",
    "Autoupdate": "Autoupdate",
    "Updater": "Updater",
    "Downloader": "Downloader",
    "Installer": "Installer",
}

fw_lines = []
for root, _, files in os.walk(app):
    for f in files:
        p = pathlib.Path(root) / f
        if p.is_symlink() or not p.is_file():
            continue
        desc = subprocess.check_output(["file", str(p)], text=True)
        if "Mach-O" not in desc:
            continue
        out_name = name_map.get(p.name, p.name.replace(" ", ""))
        out_bin = bin_dir / out_name
        if "universal binary" in desc and "arm64" in desc:
            subprocess.run(["lipo", "-thin", "arm64", str(p), "-output", str(out_bin)], check=True)
        else:
            subprocess.run(["cp", str(p), str(out_bin)], check=True)
        otool_out = subprocess.check_output(["otool", "-L", str(out_bin)], text=True)
        fw_lines.append(f"=== {out_name} ===\n{otool_out}")
        strings_out = subprocess.check_output(["strings", "-n", "5", str(out_bin)], text=True, errors="ignore")
        (str_dir / f"{out_name}.txt").write_text(strings_out)
        nm_proc = subprocess.run(["nm", "-a", str(out_bin)], capture_output=True, text=True, errors="ignore")
        dem = subprocess.run(["xcrun", "swift-demangle"], input=nm_proc.stdout, capture_output=True, text=True, errors="ignore")
        (sym_dir / f"{out_name}.txt").write_text(dem.stdout if dem.returncode == 0 else nm_proc.stdout)

(rel / "frameworks.txt").write_text("".join(fw_lines))
PYEOF

# Compute changed vs unchanged binaries against baseline and generate UPSTREAM_DELTA.md
CHANGED_LIST="$(python3 - <<PYEOF
import datetime, hashlib, json, pathlib, re, subprocess

base = pathlib.Path("$ANALYSIS_ROOT")
rel = pathlib.Path("$REL_DIR")
base_ver = "$BASELINE_VERSION"
target_ver = "$TARGET_VERSION"
force_all = $FORCE_ALL_GHIDRA == 1

def sha256_map(directory: pathlib.Path):
    out = {}
    if not directory.exists():
        return out
    for f in sorted(directory.iterdir()):
        if f.is_file():
            out[f.name] = hashlib.sha256(f.read_bytes()).hexdigest()
    return out

base_hashes = sha256_map(base / "bin-arm64")
target_hashes = sha256_map(rel / "bin-arm64")
(rel / "binary-hashes.json").write_text(json.dumps(target_hashes, indent=2, sort_keys=True))

changed = [k for k in sorted(target_hashes) if force_all or base_hashes.get(k) != target_hashes[k]]
unchanged = [k for k in sorted(target_hashes) if k not in changed]

def loc_keys(p):
    if not p.exists(): return set()
    return set(re.findall(r'^\s*"([^"]+)"\s*=>', p.read_text(errors="ignore"), re.M))

def swift_files(p):
    if not p.exists(): return set()
    return set(re.findall(r'Sidebar/[A-Za-z0-9_/+.-]+\.swift', p.read_text(errors="ignore")))

def setting_ids(p):
    if not p.exists(): return set()
    return set(re.findall(r'\b(?:general|style|behaviour|behavior|applications|shortcuts|windowSnap|windowSwitcher|features|extras|expert)\.[a-zA-Z0-9_.]+\b', p.read_text(errors="ignore")))

def frameworks(p):
    if not p.exists(): return set()
    return set(re.findall(r'/(?:System/Library|usr/lib)/[^\s(]+', p.read_text(errors="ignore")))

base_loc_file = base / "Localizable.baseline.txt"
if not base_loc_file.exists() and (base / "Sidebar.app/Contents/Resources/en.lproj/Localizable.strings").exists():
    out = subprocess.check_output(["plutil", "-p", str(base / "Sidebar.app/Contents/Resources/en.lproj/Localizable.strings")], text=True)
    base_loc_file.write_text(out)

b_loc = loc_keys(base_loc_file)
t_loc = loc_keys(rel / "Localizable.txt")
b_mod = swift_files(base / "strings/Sidebar.txt")
t_mod = swift_files(rel / "strings/Sidebar.txt")
b_set = setting_ids(base / "strings/Sidebar.txt")
t_set = setting_ids(rel / "strings/Sidebar.txt")
b_fw = frameworks(base / "frameworks.txt")
t_fw = frameworks(rel / "frameworks.txt")

md = [
    f"# Upstream Sidebar Delta ({base_ver} -> {target_ver})",
    "",
    f"## Changed / New Binaries ({len(changed)} changed, {len(unchanged)} unchanged)",
    *([f"- \`{b}\`" for b in changed] if changed else ["- None"]),
    "",
    f"## Localization Keys (+{len(t_loc - b_loc)} / -{len(b_loc - t_loc)})",
    *([f"- \`+ {k}\`" for k in sorted(t_loc - b_loc)[:120]] if (t_loc - b_loc) else ["- None"]),
    "",
    f"## New Swift Modules (+{len(t_mod - b_mod)})",
    *([f"- \`{m}\`" for m in sorted(t_mod - b_mod)] if (t_mod - b_mod) else ["- None"]),
    "",
    f"## New Setting IDs (+{len(t_set - b_set)})",
    *([f"- \`{s}\`" for s in sorted(t_set - b_set)] if (t_set - b_set) else ["- None"]),
    "",
    f"## New Frameworks (+{len(t_fw - b_fw)})",
    *([f"- \`{f}\`" for f in sorted(t_fw - b_fw)] if (t_fw - b_fw) else ["- None"]),
    ""
]
(rel / "UPSTREAM_DELTA.md").write_text("\n".join(md))

manifest = {
    "baselineVersion": base_ver,
    "targetVersion": target_ver,
    "syncedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "changedBinaries": changed,
    "unchangedBinaries": unchanged,
    "decompiledBinaries": [],
    "ghidraExecuted": False,
}
(rel / "sync-manifest.json").write_text(json.dumps(manifest, indent=2))
print(" ".join(changed))
PYEOF
)"

ANALYZE_HEADLESS="$(ls -1 /opt/homebrew/Cellar/ghidra/*/libexec/support/analyzeHeadless 2>/dev/null | sort -V | tail -n 1 || true)"
JAVA_HOME_CANDIDATE="$(ls -1d /opt/homebrew/opt/openjdk*/libexec/openjdk.jdk/Contents/Home 2>/dev/null | sort -V | tail -n 1 || true)"

DECOMPILED_BINARIES=()
if [ "$SKIP_GHIDRA" -eq 0 ] && [ -n "$ANALYZE_HEADLESS" ] && [ -x "$ANALYZE_HEADLESS" ] && [ -n "$CHANGED_LIST" ]; then
  export HOME="$ANALYSIS_ROOT/.ghidra-home"
  if [ -n "$JAVA_HOME_CANDIDATE" ]; then
    export JAVA_HOME="$JAVA_HOME_CANDIDATE"
    export PATH="$JAVA_HOME/bin:$PATH"
  fi
  export JAVA_TOOL_OPTIONS="-Duser.home=$ANALYSIS_ROOT/.ghidra-home"
  export GHIDRA_HEADLESS_JAVA_OPTIONS="-Duser.home=$ANALYSIS_ROOT/.ghidra-home"
  export GHIDRA_HEADLESS_MAXMEM="8G"
  mkdir -p "$REL_DIR/ghidra-proj"

  for bin_name in $CHANGED_LIST; do
    echo "Running Ghidra headless decompilation on changed binary: $bin_name"
    "$ANALYZE_HEADLESS" "$REL_DIR/ghidra-proj" "Sidebar_$TARGET_VERSION" \
      -import "$REL_DIR/bin-arm64/$bin_name" \
      -overwrite \
      -scriptPath "$ANALYSIS_ROOT/ghidra-scripts" \
      -postScript ExportDecompiled.java "$REL_DIR/decompiled" \
      -analysisTimeoutPerFile 1200
    DECOMPILED_BINARIES+=("$bin_name")
  done

  python3 - <<PYEOF
import json, pathlib
rel = pathlib.Path("$REL_DIR")
manifest_path = rel / "sync-manifest.json"
data = json.loads(manifest_path.read_text())
data["decompiledBinaries"] = "${DECOMPILED_BINARIES[*]-}".split()
data["ghidraExecuted"] = True
manifest_path.write_text(json.dumps(data, indent=2))
PYEOF
fi

echo "Done syncing upstream release $TARGET_VERSION into $REL_DIR"
