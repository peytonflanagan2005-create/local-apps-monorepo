#!/usr/bin/env python3
import hashlib
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent / "packages" / "zotero-plugins"
RAW_BASE = "https://raw.githubusercontent.com/peytonflanagan2005-create/local-apps-monorepo/main/packages/zotero-plugins"

MANIFESTS = [
    ("update.json", "research-map@peytonflanagan", "Research-Map-0.1.0-alpha.27.xpi"),
    ("quote-to-word-update.json", "quote-to-word@peytonflanagan", "Quote-to-Word-0.4.0.xpi"),
]

check_only = "--check" in sys.argv
errors = 0

for manifest_name, addon_id, default_xpi in MANIFESTS:
    manifest_path = ROOT / manifest_name
    data = json.loads(manifest_path.read_text())
    updates = data["addons"][addon_id]["updates"]
    for entry in updates:
        xpi_name = pathlib.Path(entry["update_link"]).name or default_xpi
        xpi_path = ROOT / xpi_name
        if not xpi_path.exists():
            print(f"Missing XPI: {xpi_path}", file=sys.stderr)
            errors += 1
            continue
        expected_hash = "sha256:" + hashlib.sha256(xpi_path.read_bytes()).hexdigest()
        expected_link = f"{RAW_BASE}/{xpi_name}"
        if check_only:
            if entry.get("update_hash") != expected_hash:
                print(f"Hash mismatch in {manifest_name}: {entry.get('update_hash')} != {expected_hash}", file=sys.stderr)
                errors += 1
            if entry.get("update_link") != expected_link:
                print(f"Link mismatch in {manifest_name}: {entry.get('update_link')} != {expected_link}", file=sys.stderr)
                errors += 1
        else:
            entry["update_hash"] = expected_hash
            entry["update_link"] = expected_link
            print(f"Updated {manifest_name}: {xpi_name} -> {expected_hash}")

    if not check_only:
        manifest_path.write_text(json.dumps(data, indent=2) + "\n")

if errors:
    sys.exit(1)
print("All Zotero update manifests verified.")
