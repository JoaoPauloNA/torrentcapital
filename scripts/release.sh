#!/bin/bash
set -euo pipefail
TC_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TC_DIST="${1:?Informe a pasta de saída}"
TC_VERSION="${2:?Informe a versão, por exemplo 0.1.0}"
[[ "$TC_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Versão inválida' >&2; exit 1; }
TC_DIST="$(cd "$TC_DIST" && pwd)"
TC_APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TC_DIST/TorrentCapital.app/Contents/Info.plist")"
[[ "$TC_APP_VERSION" == "$TC_VERSION" ]] || { echo 'Versão do app diverge da release' >&2; exit 1; }
TC_TOOLS="$(bash "$TC_ROOT/scripts/sparkle-tools.sh")"
TC_ARCHIVES="$TC_DIST/update"
mkdir -p "$TC_ARCHIVES"
ditto -c -k --sequesterRsrc --keepParent "$TC_DIST/TorrentCapital.app" "$TC_ARCHIVES/TorrentCapital-$TC_VERSION-arm64.zip"
TC_ARGS=(--maximum-deltas 0 --download-url-prefix "https://github.com/JoaoPauloNA/torrentcapital/releases/download/v$TC_VERSION/" --link 'https://github.com/JoaoPauloNA/torrentcapital' "$TC_ARCHIVES")
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    printf '%s' "$SPARKLE_PRIVATE_KEY" | "$TC_TOOLS/generate_appcast" --ed-key-file - "${TC_ARGS[@]}"
else
    "$TC_TOOLS/generate_appcast" --account app.torrentcapital.updates "${TC_ARGS[@]}"
fi
(cd "$TC_DIST" && shasum -a 256 TorrentCapital.dmg > SHA256SUMS)
(cd "$TC_ARCHIVES" && shasum -a 256 "TorrentCapital-$TC_VERSION-arm64.zip" >> "$TC_DIST/SHA256SUMS")
python3 "$TC_ROOT/scripts/verify-release.py" "$TC_DIST"
printf 'Atualização assinada: %s\n' "$TC_ARCHIVES/appcast.xml"
