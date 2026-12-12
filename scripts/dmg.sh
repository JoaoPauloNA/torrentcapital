#!/bin/bash
set -euo pipefail
TC_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TC_CACHE="${TORRENTCAPITAL_BUILD_DIR:-$HOME/Library/Caches/TorrentCapitalBuild}"
TC_DIST="${1:-$TC_CACHE/dist}"
TC_PY="$TC_CACHE/tools-venv/bin/python"
[[ -d "$TC_DIST/TorrentCapital.app" ]] || { echo 'Compile o app antes de criar o DMG.' >&2; exit 1; }
if [[ ! -x "$TC_PY" ]]; then
    python3 -m venv "$TC_CACHE/tools-venv"
    "$TC_PY" -m pip install -r "$TC_ROOT/scripts/requirements.txt"
fi
TC_STAGE="$(mktemp -d "$TC_CACHE/dmg.XXXXXXXX")"
TC_MOUNT="$TC_STAGE/mount"
mkdir -p "$TC_MOUNT"
TC_MOUNTED=false
cleanup() {
    if [[ "$TC_MOUNTED" == true ]]; then hdiutil detach "$TC_MOUNT" >/dev/null; fi
    rm -rf "$TC_STAGE"
}
trap cleanup EXIT
hdiutil create -quiet -size 128m -type SPARSE -fs HFS+ -volname TorrentCapital "$TC_STAGE/installer.sparseimage"
hdiutil attach -quiet -nobrowse -mountpoint "$TC_MOUNT" "$TC_STAGE/installer.sparseimage"
TC_MOUNTED=true
ditto "$TC_DIST/TorrentCapital.app" "$TC_MOUNT/TorrentCapital.app"
ln -s /Applications "$TC_MOUNT/Applications"
mkdir -p "$TC_MOUNT/.background"
swift "$TC_ROOT/scripts/installer-background.swift" "$TC_MOUNT/.background/installer.png"
"$TC_PY" "$TC_ROOT/scripts/installer-layout.py" "$TC_MOUNT"
hdiutil detach "$TC_MOUNT" >/dev/null
TC_MOUNTED=false
hdiutil convert -quiet "$TC_STAGE/installer.sparseimage" -format UDZO -o "$TC_STAGE/TorrentCapital.dmg"
hdiutil verify -quiet "$TC_STAGE/TorrentCapital.dmg"
mv -f "$TC_STAGE/TorrentCapital.dmg" "$TC_DIST/TorrentCapital.dmg"
printf 'Instalador criado: %s/TorrentCapital.dmg\n' "$TC_DIST"
