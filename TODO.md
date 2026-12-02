# macTweak Roadmap / TODO

All planned modules have been implemented in `macTweak`:

- [x] **LidAngle (`macOS-LidAngleSleep`)**
  - Ported full `HIDLidAngleSensor` + sleep-below-threshold logic into `macTweak` (`LidAngleTweak`), with sleep-aware timer pausing, coalesced polling, and immediate post-wake lid check.

- [x] **Breeze (Thermal & Fan Control)**
  - Ported `CSMC`, `BreezeCore`, `macTweakHelper` (privileged LaunchDaemon with 15s fail-safe lease & 100 °C overheat protection), Boost/Fixed/Max/Auto modes, battery/AC rules, and the full Thermal & Fan Dashboard into `macTweak`, plus adaptive 1s/3s polling to reduce idle SMC wakeups.

- [x] **Menu Bar Manager (Better Hidden Bar)**
  - Implemented classic collapsible menu bar divider (`‹`/`›` + `|`) plus a **notch-aware, horizontally scrollable Overflow Bar** that discovers all menu bar extras via `AXExtrasMenuBar` (including icons clipped behind the MacBook notch) and triggers them directly via Accessibility.

- [x] **Mouse Tweaks (LinearMouse & Mos subset for Razer DeathAdder V2 Pro)**
  - Unified into a single low-power module: disables pointer acceleration via IOKit (`HIDUseLinearScalingMouseAcceleration`, 0% CPU on mouse move) for Razer DeathAdder V2 Pro (USB `0x007C`, 2.4GHz `0x007D`, Bluetooth `0x008E`), reverses vertical mouse wheel scroll (leaving Apple Trackpad untouched), converts Shift + vertical scroll to horizontal scroll, provides on-demand 120Hz Mos-style smooth scrolling (step/speed/duration/Option-precision, zero idle wakeups), and includes per-app overrides (pre-configured for FL Studio).

- [x] **BlueSnooze**
  - Implemented event-driven Bluetooth off-on-sleep / restore-on-wake via `IOBluetooth` (`BlueSnoozeTweak`) with 0% CPU while awake.

- [x] **Dock Auto-Hide Animation Speed**
  - Added **Default** and **Fast** (`autohide-delay = 0`, `autohide-time-modifier = 0.5`) presets with automatic Dock restart.

- [x] **Virtual Desktop (Space) Switch Animation Speed**
  - Added **Default** and **Fast** (`expose-animation-duration = 0.1`, `workspaces-edge-delay = 0.1`) presets plus live Reduce Motion detection.

- [x] **Battery Guard (Ventura Mode on Battery)**
  - Automatically demotes Sequoia's battery-draining ML/indexing/speech daemons (`mediaanalysisd`, `mediaanalysisd-access`, `photoanalysisd`, `spotlightknowledged`, `duetexpertd`, `knowledgeconstructiond`, `corespeechd`) to Background / E-core-only QoS (`taskpolicy -b`) on battery (Mode A) or pauses `mediaanalysisd`/`photoanalysisd` on battery and resumes on AC (Mode B — Ventura parity), with zero polling on AC.

- [x] **Investigate `DriverKit-AppleBCMWLAN.dext` Wi-Fi Wakeups (Deep-Dive Completed)**
  - Confirmed via arm64e disassembly that Sequoia 15.7.3 still ships the full Apple-signed in-kernel `AppleBCMWLANBusInterfacePCIe.kext` + `AppleBCMWLANCore.kext` inside its kernelcache, and honors the ungated RELEASE boot-arg `wlan.dk=0` (under Reduced Security + `csrutil disable`, with SSV still sealed) to switch Wi-Fi back to in-kernel IOKit mode without porting Ventura's kext.
