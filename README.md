# Sift

A fast, minimal, keyboard-first launcher for macOS. Everything runs on your Mac: no account, no cloud, no network.

Press ⌥Space, type, and hit Enter.

| Type | Get |
|---|---|
| `safa` or `sfaari` | Safari |
| `120 / 4` | 30, copied with Enter |

Sift is in early development. It finds and launches apps and does arithmetic; file search is not built yet.

## Build

Requires macOS 14+, Rust 1.87+, and the Xcode Command Line Tools.

```sh
./scripts/build.sh
open build/Sift.app
```

Run the core tests with `cargo test`. To see results and timings without the UI:

```sh
build/Sift.app/Contents/MacOS/Sift --query "safari"
```

## How it works

- **`macos/`** (Swift): the UI and every macOS API, including the hotkey, app discovery, and launching.
- **`crates/sift-core`** (Rust): matching, ranking, and the calculator. It has no macOS dependencies.
- **`crates/sift-bridge`** (Rust): exposes the core to Swift through UniFFI.

Results rank by exact match, then prefix, word prefix, fuzzy, and typo. App search should stay under 10 ms, and the first results should appear within 50 ms.

## Roadmap

- [x] App search, calculator, and keyboard navigation
- [ ] Ranking by how often and how recently you use an app
- [ ] Detecting newly installed and removed apps
- [ ] File search through Spotlight, with typed paths like `~/Developer`
- [ ] Reveal in Finder and copy path
- [ ] Configurable shortcut and launch at login
- [ ] Notarized download

Not planned: AI chat, plugins, clipboard history, snippets, sync, or other platforms.
