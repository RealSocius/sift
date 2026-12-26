#!/bin/bash
# Builds build/Sift.app. Needs Rust and the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

# Don't set MACOSX_DEPLOYMENT_TARGET: 14.0 makes rustc unable to load proc
# macros. Rust targets macOS 11 by default; Package.swift sets the app's minimum.
root=$PWD
generated=$root/build/generated
app=$root/build/Sift.app

echo "==> Rust core"
# The generator builds in the debug profile, so both can compile at once.
cargo build --quiet -p sift-bridge --features bindgen --bin uniffi-bindgen &
bindgen_build=$!
cargo build --release -p sift-bridge --lib
wait "$bindgen_build"

echo "==> Swift bindings"
rm -rf "$generated"
target/debug/uniffi-bindgen generate --library target/release/libsift_bridge.dylib \
    --language swift --out-dir "$generated"
mkdir -p macos/Sources/SiftBridge macos/Sources/sift_bridgeFFI
# Leaves unchanged files alone so Swift doesn't recompile them.
copy_if_changed() { cmp -s "$1" "$2" || cp "$1" "$2"; }
copy_if_changed "$generated/sift_bridge.swift" macos/Sources/SiftBridge/sift_bridge.swift
copy_if_changed "$generated/sift_bridgeFFI.h" macos/Sources/sift_bridgeFFI/sift_bridgeFFI.h
copy_if_changed "$generated/sift_bridgeFFI.modulemap" macos/Sources/sift_bridgeFFI/module.modulemap

echo "==> Swift app"
# Link from a folder holding only the static library; beside the dylib, the
# linker would pick the dylib.
mkdir -p build/lib
cp target/release/libsift_bridge.a build/lib/
# SwiftPM doesn't track the Rust library, so force a relink.
rm -f macos/.build/release/Sift
swift build --package-path macos -c release -Xlinker "-L$root/build/lib"

echo "==> Bundle"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp macos/.build/release/Sift "$app/Contents/MacOS/Sift"
cp macos/Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "Built $app"
