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
  - Automatically throttles Sequoia's runaway ML/indexing/speech daemons (`mediaanalysisd`, `photoanalysisd`, `spotlightknowledged`, `duetexpertd`, `knowledgeconstructiond`, `corespeechd`, plus root-owned `mds_stores` via the privileged helper) to E-cores via `taskpolicy -b` while on battery (Mode A), or pauses `mediaanalysisd`/`photoanalysisd` on battery and resumes on AC (Mode B — Ventura parity), with zero polling on AC.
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

---

## macOS Sequoia Power-Draw Findings & System-Level Fixes (Apple Silicon)

When comparing macOS Sequoia 15.7.x against macOS Ventura 13.7.x on an Apple Silicon MacBook Pro (M1 Max), two major OS-level power regressions stand out:

| Regression in Sequoia | Root Cause | Fix |
|---|---|---|
| **Runaway ML / indexing daemons on battery** | Sequoia removed Ventura's `AllowBattery=0`, `RequireScreenSleep=1`, and `CPUIntensive=1` gates from `com.apple.mediaanalysisd.plist` and added `dasd` FastPass (`"Fast pass activities are allowed to run on battery. Ignoring requiresExternalPower setting."`), letting `mediaanalysisd` burn hours of CPU on battery. | Handled automatically by **Battery Guard** in `macTweak` (pauses `mediaanalysisd`/`photoanalysisd` on battery and throttles `spotlightknowledged`, `duetexpertd`, `knowledgeconstructiond`, `corespeechd` to E-cores; restores everything on AC). No SIP change required. |
| **User-space DriverKit Wi-Fi (`.dext`) wakeups** | Sequoia moved Broadcom Wi-Fi into user space (`com.apple.DriverKit-AppleBCMWLAN.dext`), generating millions of idle wakeups, context switches, and Mach IPC round-trips for normal `en0` traffic. | Switch back to Sequoia's own Apple-signed **in-kernel** Wi-Fi driver (`AppleBCMWLANBusInterfacePCIe.kext` + `AppleBCMWLANCore.kext`, still shipped inside Sequoia's kernelcache) via the `wlan.dk=0` boot-arg below. **SSV stays sealed**, and **Wi-Fi, AirDrop (`awdl0`), and iPhone Mirroring (`llw0`) continue to work.** |

### Switching Sequoia Wi-Fi Back to In-Kernel Kext (`wlan.dk=0`)

Sequoia's `DriverKit-AppleBCMWLAN.dext` honors the `wlan.dk=0` boot-arg in RELEASE builds, disabling the `.dext` and letting the in-kernel `AppleBCMWLANBusInterfacePCIe.kext` + `AppleBCMWLANCore.kext` own `wlan@0`. Because Apple Silicon filters `boot-args` under Full Security / SIP, this requires **Reduced Security** + **SIP disabled** (Signed System Volume remains **Sealed**).

1. **Enter Paired Recovery:** Shut down completely → press and hold the **Power** button until *"Loading startup options"* appears → **Options → Continue** → authenticate as an admin Volume Owner.
2. **Set Reduced Security:** Top menu bar → **Utilities → Startup Security Utility** → select your macOS volume → **Security Policy…** → **Reduced Security** → **OK** *(do not unseal SSV)*.
3. **Disable SIP:** Top menu bar → **Utilities → Terminal** → run:
   ```bash
   csrutil disable
   reboot
   ```
   *(Note: Do **not** run `nvram boot-args` inside Recovery Terminal — RecoveryOS itself always boots with SIP enforced and will return `(iokit/common) not permitted`.)*
4. **Set `wlan.dk=0` from normal macOS:** After rebooting into macOS Sequoia, open Terminal and run:
   ```bash
   sudo nvram boot-args="wlan.dk=0"
   nvram boot-args
   ```
   Confirm it prints `boot-args	wlan.dk=0`, then do a **normal restart**.

#### Verify In-Kernel Wi-Fi Is Active
```bash
sysctl kern.bootargs
pgrep -fl DriverKit-AppleBCMWLAN          # should return nothing
kmutil showloaded | grep -i BCMWLAN       # should show AppleBCMWLANCore + AppleBCMWLANBusInterfacePCIe
ioreg -n wlan@0 -r -d 2 | grep -E '\+-o ' # should show AppleBCMWLANBusInterfacePCIe -> AppleBCMWLANCore
diskutil apfs list | grep -A 3 'Snapshot Disk:' # Snapshot Sealed: Yes
```

#### Revert to Default DriverKit Wi-Fi
```bash
sudo nvram -d boot-args
```
Then restart normally (and optionally re-enable SIP / Full Security in Recovery).

---

### Troubleshooting: RecoveryOS Rejecting All Passwords (Window Jiggle / *"Your Mac has no volumes to recover"*)

#### Symptom & Root Cause
When booting into Paired Recovery on an Apple Silicon Mac with **FileVault Off** (`FileVault: No (Encrypted at rest)`), RecoveryOS may dead-end at **"Your Mac has no volumes to recover."** and reject **every** admin password (even a freshly created admin with a valid SecureToken) with a window jiggle in **Startup Disk**.

You can confirm this exact issue in RecoveryOS's persistent log at `/System/Volumes/Hardware/recoverylogd/recoverylogd.0`:
```text
KeyRecoveryAssistant: APFSVolumeGetSiDPState for volume:/dev/disk3s7 (...) returned entangled: 1, needsRecovery: 1, noRecoveryPossible: 0
KeyRecoveryAssistant: aks_fv_get_last_known_gp_state returned an error: -536870160
KeyRecoveryAssistant: Hiding APFS volume 'macOS', no FV recovery keys available
KeyRecoveryAssistant: Displaying custom completion message: 'Your Mac has no volumes to recover.'
```

Why it happens:
- Even when live macOS reports `needsRecovery: 0`, RecoveryOS sees the Silicon Data Protection (SiDP) volume as `entangled: 1, needsRecovery: 1` and refuses to auto-unlock it.
- It falls back to requiring a **FileVault** unlock (`aks_fv_get_last_known_gp_state`), which returns `-536870160` (`kIOReturnNotFound`) because FileVault is Off and **no user password or recovery key wraps the APFS volume encryption key**.

#### Fix
1. In normal macOS, open **System Settings → Privacy & Security → FileVault** and click **Turn On…**.
   - On Apple Silicon, the internal SSD is already hardware-encrypted at rest, so enabling FileVault completes in **seconds** (no full-disk re-encryption).
   - Choose **"Create a recovery key and do not use my iCloud account"** and write down / photograph the 24-character Personal Recovery Key.
2. Before rebooting, verify in Terminal that the Personal Recovery User and Preboot were registered:
   ```bash
   fdesetup status                   # FileVault is On.
   diskutil apfs listCryptoUsers /   # should include "Personal Recovery User"
   ```
3. Reboot into Recovery (**Hold Power → Options**). RecoveryOS will now authenticate your admin password (or the 24-character Recovery Key via *"Forgot all passwords?"*) cleanly.
4. After completing your Recovery changes, you can leave FileVault On (zero performance/battery overhead on Apple Silicon and prevents the lockout from recurring) or turn it back Off in System Settings.
