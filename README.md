# macTweak

A lightweight, modular macOS menu bar utility that consolidates everyday macOS behavior, input, thermal, and power tweaks into a single native Swift app.

## Features

- **Auto-Quit on Last Window Close**
  - Quits regular apps when their last window closes (ignoring menu-bar-only/background apps), with multi-Space/minimized window protection and a per-app exclusion list.
- **Dock Click → New Window in Current Space**
  - Pairs with Mission Control's *"When switching to an application, switch to a Space with open windows for the application"* turned **off**. Clicking a running app's Dock icon with no window on the current Space opens a new window right here instead of switching Spaces.
- **Notch-Aware Menu Bar Manager**
  - Collapsible menu bar divider (`‹`/`›` + `|`, like Hidden Bar) paired with a **horizontally scrollable Overflow Bar** that discovers and clicks menu bar items even when macOS clips them behind the MacBook notch.
- **Mouse Tweaks (LinearMouse + Mos subset)**
  - Tailored to the **Razer DeathAdder V2 Pro** (USB / 2.4GHz / Bluetooth) without touching the built-in Apple Trackpad: disables pointer acceleration via IOKit (0% CPU on mouse move), reverses vertical mouse wheel scroll, maps Shift + scroll to horizontal scroll, adds on-demand 120Hz smooth scrolling (step, speed, duration, Option-precision), and supports per-app overrides (FL Studio pre-configured).
- **Thermal & Fan Control (Breeze)**
  - Full Apple Silicon SMC sensor reading, Boost / Fixed / Max / Auto modes, palm-rest guard, AC vs. battery rules, live Thermal & Fan Dashboard, and a fail-safe privileged fan helper (15s lease + overheat protection) with adaptive 1s/3s polling.
- **Lid Angle Sleep (LidAngle)**
  - Reads the MacBook lid angle sensor via `IOHIDManager` and puts the Mac to sleep at or below a configurable angle threshold, with sleep-aware timer pausing and immediate post-wake checks.
- **BlueSnooze**
  - Event-driven Bluetooth off-on-sleep and restore-on-wake (only if Bluetooth was on before sleep), using 0% CPU while awake.
- **Battery Guard (Ventura Mode on Battery)**
  - Automatically throttles Sequoia's runaway ML/indexing/speech daemons (`mediaanalysisd`, `photoanalysisd`, `spotlightknowledged`, `duetexpertd`, `knowledgeconstructiond`, `corespeechd`) to E-cores via `taskpolicy -b` while on battery (Mode A), or pauses `mediaanalysisd`/`photoanalysisd` on battery and resumes on AC (Mode B — Ventura parity), with zero polling on AC.
- **Animation Speed Presets**
  - **Default** / **Fast** presets for Dock auto-hide speed (`autohide-delay = 0`, `autohide-time-modifier = 0.5`) and Mission Control / Space switching (`expose-animation-duration = 0.1`, `workspaces-edge-delay = 0.1`), plus Reduce Motion status and shortcut.

See [TODO.md](TODO.md) for the implementation checklist.

## Requirements

- macOS 14 (Sonoma) or later (Apple Silicon)
- Accessibility permission (**System Settings → Privacy & Security → Accessibility**)

## Build, Test & Install

```bash
swift test            # run unit tests
./build.sh            # build ./build/macTweak.app (with embedded fan helper)
./build.sh --install  # build and install to /Applications/macTweak.app
```

> **Code Signing:** `build.sh` automatically uses an `Apple Development` signing identity from your keychain if available (so macOS preserves Accessibility permission across rebuilds and the fan helper can verify the app's team ID), or falls back to ad-hoc signing (`-`). You can also override it via `CODESIGN_IDENTITY="..." ./build.sh`.
