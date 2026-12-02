# macTweak

A lightweight, modular macOS menu bar utility that consolidates everyday macOS behavior tweaks into a single native Swift app.

## Features

- **Auto-Quit on Last Window Close**
  - Automatically quits regular apps when their last window is closed (ignoring menu-bar-only/background apps).
  - Optionally keeps apps running if they still have a window open on another Space or minimized.
  - Per-app exclusion list (Finder excluded by default).

- **Dock Click → New Window in Current Space**
  - Pairs with macOS Mission Control's *"When switching to an application, switch to a Space with open windows for the application"* turned **off**.
  - When you click a running app's Dock icon and it has no visible window on the current Space, opens a new window in the current Space (via `File → New Window`, falling back to `⌘N`) instead of leaving you windowless or switching Spaces.
  - Per-app exclusion list for single-window apps.

- **Menu Bar UI & Activity Log**
  - Quick toggles, Launch at Login, exclusion pickers, and a live Activity Log to see every action taken.

See [TODO.md](TODO.md) for planned modules and upcoming tweaks.

## Requirements

- macOS 14 (Sonoma) or later
- Accessibility permission (**System Settings → Privacy & Security → Accessibility**)

## Build & Run

```bash
./build.sh            # builds ./build/macTweak.app
./build.sh --install  # builds and installs to /Applications/macTweak.app
```

> **Code Signing:** `build.sh` automatically uses an `Apple Development` signing identity from your keychain if available (so macOS preserves Accessibility permission across rebuilds), or falls back to ad-hoc signing (`-`). You can also override it via `CODESIGN_IDENTITY="..." ./build.sh`.
