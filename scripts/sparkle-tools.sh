#!/bin/bash
set -euo pipefail
TC_CACHE="${TORRENTCAPITAL_BUILD_DIR:-$HOME/Library/Caches/TorrentCapitalBuild}"
TC_TOOLS="$TC_CACHE/sparkle-tools"
if [[ ! -x "$TC_TOOLS/bin/generate_appcast" ]]; then
    mkdir -p "$TC_TOOLS"
    curl --fail --location --silent --show-error 'https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-2.10.1.tar.xz' -o "$TC_TOOLS/release.tar.xz"
    printf '%s  %s\n' '1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27' "$TC_TOOLS/release.tar.xz" | shasum -a 256 -c - >&2
    tar -xf "$TC_TOOLS/release.tar.xz" -C "$TC_TOOLS"
fi
printf '%s\n' "$TC_TOOLS/bin"
