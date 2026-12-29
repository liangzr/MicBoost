# Libraries

`scripts/libraries.sh` downloads `libdf.a` and `libecho.a` for Apple silicon and checks them against a fixed SHA-256. To build them yourself, use `MACOSX_DEPLOYMENT_TARGET=13.0` throughout.

## libdf.a: noise reduction

[DeepFilterNet](https://github.com/Rikorose/DeepFilterNet) at commit `7b14b895fe7fc42cab72b4a4c1e49c982bd6404b`, MIT or Apache-2.0. The model, `DeepFilterNet3_onnx.tar.gz`, comes from the same commit.

With Rust 1.84, copy `deepfilter/Cargo.lock` over the upstream one, which is out of date, then run this in the root of that repository. The result is in `target/release/`.

```sh
cargo build --release -p deep_filter --no-default-features --features capi --lib
```

## libecho.a: echo cancellation

`echo/echo.cc` plus [webrtc-audio-processing](https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing) at tag `v2.1`, BSD-3-Clause, which bundles Abseil, Apache-2.0.

1. In that repository, run `meson setup build --default-library=static --buildtype=release --wrap-mode=forcefallback && ninja -C build`.
2. Compile `echo.cc` with `-std=c++17 -O2 -DWEBRTC_POSIX -DWEBRTC_MAC -DWEBRTC_LIBRARY_IMPL -DWEBRTC_APM_DEBUG_DUMP=0 -DNDEBUG` against its `webrtc/` folder and the Abseil subproject.
3. Merge `echo.o` and every `.a` in `build/` with `libtool -static`.

The published copies were also prelinked with `ld -r`, which keeps only what MicBoost calls visible and drops debug information.
