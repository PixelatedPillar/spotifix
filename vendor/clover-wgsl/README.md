# Clover WGSL to Metal translator

Retrine adapted this [Clover translator](https://github.com/SpyGdev/Clover/tree/3c1fc529d5a4b653ba562360229e7c3407057da1/harness/shader-port/wgsl) for the iOS tweak.
It uses the Naga version pinned in Cargo.lock and translates assembled WGSL in process.

Run `cargo test --locked` here for the translator tests. On macOS, `bash smoke.sh` also tests the C interface and compiles the resulting Metal source.
The tweak runs `bash build-ios.sh` with the iOS target installed through rustup or a matching Rust source tree. It links `build/ios/libclover_wgsl.a`.
Keep panic unwinding enabled so an internal compiler failure can be returned to the caller as an error.

The C interface and memory ownership rules are in [clover_wgsl.h](include/clover_wgsl.h).
See [third-party licences](THIRD_PARTY_LICENSES.txt) for dependencies.
