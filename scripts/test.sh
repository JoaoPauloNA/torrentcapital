#!/bin/bash
set -euo pipefail
TC_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TC_CACHE="${TORRENTCAPITAL_BUILD_DIR:-$HOME/Library/Caches/TorrentCapitalBuild}"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_TARGET_DIR="$TC_CACHE/rust"
export TORRENTCAPITAL_LIBRARY="$CARGO_TARGET_DIR/release/libtorrentcapital_engine.dylib"
cd "$TC_ROOT"
cargo fmt --manifest-path engine/Cargo.toml --check
cargo test --release --locked --manifest-path engine/Cargo.toml
cargo build --release --locked --manifest-path engine/Cargo.toml
python3 Tests/integration.py
