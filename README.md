# Sift

A fast, minimal, keyboard-first launcher for macOS. Everything runs on your Mac: no account, no cloud, no network.

Press ⌥Space, type, and hit Enter.

| Type | Get |
|---|---|
| `safa` or `sfaari` | Safari |
| `readme` | Files and folders with that in their name |
| `120 / 4` or `sqrt(9)` | 30 or 3, copied with Enter |

What you open often and recently ranks higher. Sift is in early development.

## Install

Requires macOS 14+.

**Download** (Apple silicon): get the zip from [Releases](https://github.com/vincenzoauricchio/sift/releases), unzip it, and move Sift to `/Applications`. The app isn't notarized, so macOS blocks it the first time. To allow it, go to System Settings → Privacy & Security and choose Open Anyway.

**Build from source**, with Rust 1.87+ and the Xcode Command Line Tools:

```sh
git clone https://github.com/vincenzoauricchio/sift.git
cd sift
./scripts/build.sh --install
```

This builds Sift, copies it to `/Applications`, and opens it. Without `--install` it only builds `build/Sift.app`.

To start Sift when you log in, choose Launch at Login from its menu bar icon.

### Find files in iCloud Drive

macOS hides protected folders, such as iCloud Drive, from Sift until you allow access. Choose Allow Searching All Files… from the menu bar icon, turn on Sift, and restart it. Because Sift isn't signed with an Apple developer certificate, you have to do this again after each update.

### Use ⌘Space instead

Turn off Spotlight's shortcut in System Settings → Keyboard → Keyboard Shortcuts → Spotlight, then run this and restart Sift:

```sh
defaults write dev.sift.Sift shortcutModifier command
```

`control` works too, and `option` is the default.

## Develop

Run the core tests with `cargo test`. To see results and timings without the UI:

```sh
build/Sift.app/Contents/MacOS/Sift --query "safari"
```

## How it works

- **`macos/`** (Swift): the UI and every macOS API, including the hotkey, app discovery, Spotlight, and launching.
- **`crates/sift-core`** (Rust): matching, ranking, usage history, and the calculator. It uses no macOS APIs.
- **`crates/sift-bridge`** (Rust): exposes the core to Swift through UniFFI.

Results rank by exact match, then prefix, word prefix, fuzzy, and typo, plus a boost for usage that halves every two weeks without use. History stays in `~/Library/Application Support/Sift/usage.db`.

Files come from Spotlight's index of your home folder and arrive just after apps. They match by name without typo tolerance. Hidden files, `~/Library`, and package caches are left out.

App search should stay under 10 ms, and the first results should appear within 50 ms.

## Roadmap

- [x] App search, calculator, and keyboard navigation
- [x] Ranking by how often and how recently you use something
- [x] File search through Spotlight
- [ ] Detecting newly installed and removed apps
- [ ] Typed paths like `~/Developer`
- [ ] Reveal in Finder and copy path
- [x] Launch at login
- [ ] Settings window
- [ ] Notarized download

Not planned: AI chat, plugins, clipboard history, snippets, sync, or other platforms.

## License

[MIT](LICENSE)
