#!/bin/bash
# Builds build/Sift.app. Needs Rust and the Xcode Command Line Tools.
# With --install, also copies it to /Applications and opens it.
# With --dev, adds the --query option. Never release that: other programs could
# use it to list files that only Sift may read.
# SIGN_IDENTITY names a certificate to sign with. With one, macOS keeps the
# permissions you gave Sift when you install a new build.
set -euo pipefail

install=false
swift_flags=()
case "${1:-}" in
    "") ;;
    --install) install=true ;;
    --dev) swift_flags=(-Xswiftc -DDEV) ;;
    *) echo "Usage: $0 [--install | --dev]" >&2; exit 2 ;;
esac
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
# Keeps the builder's home folder out of the binary.
RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=~" cargo build --release -p sift-bridge --lib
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
swift build --package-path macos -c release -Xlinker "-L$root/build/lib" \
    ${swift_flags[@]+"${swift_flags[@]}"}  # Bash 3.2 calls an empty list unset.

echo "==> Bundle"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp macos/.build/release/Sift "$app/Contents/MacOS/Sift"
strip -S -x "$app/Contents/MacOS/Sift"  # Debug symbols hold local paths too.
cp macos/Resources/Info.plist "$app/Contents/Info.plist"
cp macos/Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp scripts/install.sh "$app/Contents/Resources/install.sh"  # For updates.
# The hardened runtime keeps other programs from loading code into Sift and
# using its access to files.
# SwiftPM marks the app as built with the SDK of the oldest macOS it runs on, and
# then newer versions give it their old look.
xcrun vtool -set-build-version macos 14.0 "$(xcrun --show-sdk-version)" -replace \
    -output "$app/Contents/MacOS/Sift" "$app/Contents/MacOS/Sift"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"

if $install; then
    installed=/Applications/Sift.app
    if [ -e "$installed" ]; then
        # Never replace a different app that happens to share the name.
        id=$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
        if [ "$id" != dev.sift.Sift ]; then
            echo "$installed is a different app; not replacing it." >&2
            exit 1
        fi
        rm -rf "$installed"
    fi
    # Two copies would compete for the keyboard shortcut.
    pkill -f "Sift.app/Contents/MacOS/Sift" || true
    ditto "$app" "$installed"
    # macOS can briefly refuse to open an app that was just replaced.
    open "$installed" 2>/dev/null || { sleep 2; open "$installed"; }
    echo "Installed $installed"
fi
