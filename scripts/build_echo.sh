#!/usr/bin/env bash
# Build the echo canceller (echo/, Rust) into echo/target/release/libskyfall_echo.dylib,
# where the tests, the benches and scripts/build_app.sh find it.
#
#   scripts/build_echo.sh
#
# Needs cargo 1.91 or later (https://rustup.rs). The versions of all crates are
# pinned in echo/Cargo.lock.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=config/app.env
source "$root/config/app.env"

command -v cargo >/dev/null || {
	echo "cargo not found: install Rust from https://rustup.rs" >&2
	exit 1
}
export MACOSX_DEPLOYMENT_TARGET="$MIN_MACOS"
# No paths of this Mac in the library.
export RUSTFLAGS="--remap-path-prefix=$root=. --remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=cargo -C link-arg=-Wl,-install_name,@rpath/libskyfall_echo.dylib"
cd "$root/echo"
cargo build --release --locked
echo "==> $root/echo/target/release/libskyfall_echo.dylib"
