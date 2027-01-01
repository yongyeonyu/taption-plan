#!/bin/bash
set -eu
# 고정한 tinyasr 원본 디렉터리에서 실행. rust-src가 있는 Rust 1.100.1 기준.
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$HOME=/home/build"$'\x1f'"--remap-path-prefix=$PWD=/src/tinyasr"
export CARGO_TARGET_DIR="$PWD/target" TMPDIR="$PWD/tmp"
mkdir -p "$TMPDIR"
echo 'module TinyASR { header "tinyasr.h" export * }' > include/module.modulemap
for target in aarch64-apple-ios-sim aarch64-apple-ios; do
  RUSTC_BOOTSTRAP=1 cargo build -Z build-std=std,panic_abort --release --features c-api --target "$target" -j 3
  cp "target/$target/release/libtinyasr.a" "target/$target/libTinyASR.a"
done
xcodebuild -create-xcframework -library target/aarch64-apple-ios/libTinyASR.a -headers include \
  -library target/aarch64-apple-ios-sim/libTinyASR.a -headers include -output "${OUTPUT:-TinyASR.xcframework}"
