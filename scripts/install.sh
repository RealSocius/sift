#!/bin/bash
# Installs the latest release of Sift, or updates to it. The app's settings
# run this too. With --check, only prints the latest version if it is newer.
# SIFT_APP sets where Sift is installed.
set -euo pipefail

app=${SIFT_APP:-/Applications/Sift.app}
api=${SIFT_RELEASE_API:-https://api.github.com/repos/vincenzoauricchio/sift/releases/latest}

fail() { echo "$1" >&2; exit 1; }

app_info() { plutil -extract "$2" raw -o - "$1/Contents/Info.plist" 2>/dev/null; }

# -q ignores ~/.curlrc, which could send the downloads elsewhere.
download() { curl -q -fsSL "$@"; }

# Deletes the work folder, but first puts the old app back if it was moved
# there and no new one took its place, such as when the script is stopped.
cleanup() {
    status=$?
    trap '' HUP INT TERM
    if [ -e "$work/old.app" ] && [ ! -e "$app" ] && ! mv "$work/old.app" "$app"; then
        echo "Your old Sift is in $work/old.app." >&2
    else
        rm -rf "$work"
    fi
    # Bash 3.2 would exit with 0 after some errors, so success is explicit.
    $finished || [ $status != 0 ] || status=1
    exit $status
}

# A function, so nothing runs if the download of this script is cut short.
main() {
    check=false
    case "${1:-}" in
        "") ;;
        --check) check=true ;;
        *) echo "Usage: install.sh [--check]" >&2; exit 2 ;;
    esac

    [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] ||
        fail "Downloads need Apple silicon. Build Sift from source instead."

    installed=
    if [ -e "$app" ]; then
        # Never replace a different app that happens to share the name.
        [ "$(app_info "$app" CFBundleIdentifier)" = dev.sift.Sift ] || fail "$app is a different app."
        installed=$(app_info "$app" CFBundleShortVersionString)
    fi
    [ -w "$(dirname "$app")" ] || fail "Can’t write to $(dirname "$app")."

    # On the same disk as the app, so that swapping it in is a rename.
    work=$(mktemp -d "$(dirname "$app")/.sift-install.XXXXXX")
    finished=false
    trap cleanup EXIT

    download --max-time 30 "$api" -o "$work/release.json" || fail "Couldn’t reach GitHub."
    release() { plutil -extract "$1" raw -o - "$work/release.json" 2>/dev/null; }
    latest=$(release tag_name) || fail "GitHub sent an unexpected answer."
    latest=${latest#v}

    if [ -n "$installed" ] && [ "$(printf '%s\n' "$installed" "$latest" | sort -V | tail -1)" = "$installed" ]; then
        $check || echo "Sift $installed is up to date."
        finished=true
        return
    fi
    if $check; then echo "$latest"; finished=true; return; fi

    echo "Downloading Sift ${latest}…"
    url=$(release assets.0.browser_download_url) || fail "Sift $latest has no download."
    digest=$(release assets.0.digest) || fail "Sift $latest has no checksum."
    download --max-time 300 "$url" -o "$work/Sift.zip" || fail "The download failed."
    [ "sha256:$(shasum -a 256 "$work/Sift.zip" | cut -d' ' -f1)" = "$digest" ] || fail "The download is damaged."
    ditto -x -k "$work/Sift.zip" "$work/new"
    new=$work/new/Sift.app
    [ "$(app_info "$new" CFBundleIdentifier)" = dev.sift.Sift ] || fail "The download isn’t Sift."
    codesign --verify --strict "$new" 2>/dev/null || fail "The download is damaged."

    # Swap before quitting: if macOS refuses, the old Sift keeps running.
    if [ -n "$installed" ]; then
        mv "$app" "$work/old.app" || fail "macOS didn’t allow replacing $app."
    fi
    mv "$new" "$app" || fail "macOS didn’t allow installing $app."

    # Two copies would compete for the keyboard shortcut.
    # -a, because Sift is this script's parent when updating from its settings.
    if pkill -af "^$app/Contents/MacOS/Sift"; then
        for _ in {1..50}; do
            pgrep -af "^$app/Contents/MacOS/Sift" >/dev/null || break
            sleep 0.1
        done
    fi
    # macOS can briefly refuse to open an app that was just replaced.
    open "$app" 2>/dev/null || { sleep 2; open "$app"; }
    finished=true
    echo "Installed Sift $latest."
}

main "$@"
