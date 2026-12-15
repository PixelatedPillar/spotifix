#!/bin/bash
set -euo pipefail
if [[ $# != 1 ]]; then echo "usage: bash $0 OUTPUT_DIRECTORY" >&2; exit 2; fi
SOURCE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
OUT="$(cd "$1" && pwd)"
export CARGO_HOME="$OUT/cargo-home"
export CARGO_TARGET_DIR="$OUT/target"
export TMPDIR="$OUT/tmp"
mkdir -p "$TMPDIR"
cd "$SOURCE"
rustc -Vv
cargo -V
# The lockfile is checked in; all dependency versions and checksums are pinned.
cargo test --locked --target aarch64-apple-darwin
cargo build --locked --target aarch64-apple-darwin
MAC="$CARGO_TARGET_DIR/aarch64-apple-darwin/debug/libclover_wgsl.a"
xcrun --sdk macosx clang -arch arm64 -I "$SOURCE/include" "$SOURCE/tests/smoke.c" \
    "$MAC" -lSystem -lc -lm -o "$OUT/smoke"
"$OUT/smoke" "$SOURCE/tests/smoke.wgsl" "$OUT/smoke.metal"
if xcrun --sdk macosx metal --version > "$OUT/metal-version.log" 2>&1; then
    xcrun --sdk macosx metal -std=metal2.4 -c "$OUT/smoke.metal" -o "$OUT/smoke-macos.air"
    xcrun --sdk iphoneos metal -std=ios-metal2.4 -c "$OUT/smoke.metal" -o "$OUT/smoke-ios.air"
else
    echo "WARNING: Metal toolchain unavailable; MSL native compile skipped (see $OUT/metal-version.log)." >&2
fi
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.1}"
# Homebrew includes rust-src but does not ship precompiled iOS std.
RUSTC_BOOTSTRAP=1 cargo build --locked -Zbuild-std=std,panic_abort \
    --release --target aarch64-apple-ios
IOS="$CARGO_TARGET_DIR/aarch64-apple-ios/release/libclover_wgsl.a"
xcrun --sdk iphoneos clang -target "arm64-apple-ios${IPHONEOS_DEPLOYMENT_TARGET}" \
    -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" \
    -dynamiclib -Wl,-no_adhoc_codesign -I "$SOURCE/include" "$SOURCE/tests/smoke.c" \
    "$IOS" -o "$OUT/ios-link-smoke.dylib"
echo "iOS C ABI link smoke passed (unsigned, not executed)."
echo "macOS arm64 debug archive: $MAC"
echo "iOS arm64 release archive: $IOS"
echo "C header: $SOURCE/include/clover_wgsl.h"
echo "Link archive directly, with -lSystem -lc -lm (normally implicit in clang); no C++ or Metal framework required by the translator."
