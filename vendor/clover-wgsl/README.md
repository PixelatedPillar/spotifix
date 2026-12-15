# Clover WGSL → MSL

This is the translator from [SpyGdev’s Clover](https://github.com/SpyGdev/Clover/tree/3c1fc529d5a4b653ba562360229e7c3407057da1/harness/shader-port/wgsl).
Spotifix runs `bash ios.sh` from the tweak build for an arm64 iOS 16.0 target.
The separate `build.sh` below also runs the macOS and Metal smoke checks.
For just the translator tests, run `cargo test --locked` in this folder.

Offline, in-process Naga 27.0.3 translator, pinned with `Cargo.lock`.
It accepts **fully assembled WGSL only**: no archives, imports, or app integration.

```sh
bash build.sh /absolute/path/to/output
```

Requires macOS arm64, Xcode/Command Line Tools, Rust/Cargo (tested Homebrew
1.94.1), and matching `rust-src`. All Cargo downloads, targets, temporary files,
executables, and MSL artifacts go under the supplied output directory. First
build requires network access. The iOS standard library is rebuilt using
`RUSTC_BOOTSTRAP=1 cargo build -Zbuild-std=std,panic_abort`; no target installation
or system modification is needed. iOS minimum defaults to 16.1 and can be set
with `IPHONEOS_DEPLOYMENT_TARGET`.

Outputs:

- `target/aarch64-apple-darwin/debug/libclover_wgsl.a`
- `target/aarch64-apple-ios/release/libclover_wgsl.a`
- `smoke`: native C ABI test; `smoke.metal`: its translated output
- `ios-link-smoke.dylib`: **unsigned**, link-only test, never installed/executed

Include `include/clover_wgsl.h` and link the appropriate archive. Native libraries:
`-lSystem -lc -lm` (normally implicit with Apple clang, verified by Rust's
`--print native-static-libs` and successful macOS/iOS C links). No C++ runtime
or Metal framework is required by the translator itself.

## ABI and shader contract

`clover_msl(wgsl, &error)` returns an owned UTF-8 C string or NULL.
`error` is optional and receives an owned diagnostic on failure; it is reset
to NULL on success. Release either string with `clover_free`, never libc `free`.
NULL input and invalid UTF-8 produce errors. C input pointers must be valid.
Calls share no mutable compiler state and may run concurrently.

Parse/validation/translation failures are diagnostics. Debug builds catch Rust
unwinds; release uses `panic=abort`, so an internal Rust panic or allocation
failure is fatal, not an ordinary returned compiler diagnostic.

Output targets Metal 2.4. Every entry point uses this explicit resource mapping:

| WGSL group 0 binding | Metal |
|---|---|
| 0, uniform | buffer(0) |
| 1, non-comparison sampler | sampler(0) |
| 2…7, non-array float texture_2d | texture(0)…texture(5) |

Other bound resources are rejected, even when unused. Resource variable names
are supplied by the WGSL assembler; choose renderer-recognized names such as
`chromaArtworkTexture`. Named entry points `chromaVertex`, `chromaFragment`, and
`chromaStateFragment` are checked against Naga's output name map: a name change
returns an error instead of silently breaking the renderer.

### Reflection compatibility — important for the assembler

Inspection of `tweak/Sources/Shared/ShaderPort/SGPortRenderer.m`, lines 425–441,
561–571, confirms support for Naga's fixed array wrapper:

```metal
struct type_2 { metal::float4 inner[4]; };
struct ChromaFrame {
    // ...
    type_2 paramSlots;
    type_2 paramSlotsMore;
};
```

Use WGSL fields `paramSlots: array<vec4<f32>, 4>` and
`paramSlotsMore: array<vec4<f32>, 4>` for the renderer's two 16-float banks.
**Do not use `paramSlots2`: Naga emits it as `paramSlots2_`, which the existing
renderer does not look up.** Trailing-digit names generally gain an underscore;
`color0` → `color0_` is already handled by this renderer. The tests verify this
behavior explicitly. Names `time`, `aspect`, `resolution`, `paramSlots`,
`paramSlotsMore`, texture names, and the `frame` constant-buffer argument remain
unchanged in the fixture. The renderer locates frame members in buffer(0)'s
struct, not by the buffer argument's name.

The script runs Rust contract/error/ownership tests, a linked macOS C smoke test,
and an unsigned iOS C link test. It additionally compiles generated MSL for
macOS/iOS if Apple's Metal toolchain is installed. On the tested host it was
missing, so native MSL compilation was explicitly skipped. No GPU runtime
reflection or device test was performed: reflection compatibility above is
verified from generated source and renderer implementation, not GPU reflection.
