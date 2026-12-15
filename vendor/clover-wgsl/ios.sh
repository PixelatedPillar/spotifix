#!/bin/bash
# Build only the static translator. build.sh runs separate Mac and Metal smoke tests.
set -euo pipefail
cd "$(dirname "$0")"
export CARGO_TARGET_DIR="$PWD/target"
export IPHONEOS_DEPLOYMENT_TARGET=16.0
target=aarch64-apple-ios
if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
    echo "Clover requires Rust. Install the stable toolchain with rustup." >&2
    exit 1
fi
sysroot="$(rustc --print sysroot)"
args=(--locked --release --target "$target")
if [[ ! -d "$sysroot/lib/rustlib/$target/lib" ]]; then
    if command -v rustup >/dev/null && [[ "$sysroot/bin/rustc" -ef "$(rustup which rustc 2>/dev/null || true)" ]]; then
        rustup target add "$target"
    elif [[ -d "$sysroot/lib/rustlib/src/rust/library" ]]; then
        # Homebrew ships rust-src instead of the precompiled iOS standard library.
        export RUSTC_BOOTSTRAP=1
        args+=(-Zbuild-std=std,panic_abort)
    else
        echo "Install aarch64-apple-ios for the active Rust compiler or install matching rust-src." >&2
        exit 1
    fi
fi
cargo build "${args[@]}"
