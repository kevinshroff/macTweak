# macTweak Roadmap / TODO

Planned modules and improvements to consolidate into `macTweak` (not yet implemented):

- [ ] **LidAngle (`macOS-LidAngleSleep`)**
  - Port the full functionality of `macOS-LidAngleSleep` directly into `macTweak`.

- [ ] **Breeze**
  - Port the full functionality of `Breeze` directly into `macTweak`.

- [ ] **Menu Bar Manager (Better Hidden Bar)**
  - Port Hidden Bar's collapsible menu bar functionality into `macTweak` and improve on it.
  - **Notch-aware overflow / horizontal scrolling:** On notched MacBooks, macOS clips expanded items once they reach the notch (e.g., only ~2 expanded items fit before being cut off to the left of the notch). Make the collapsible/overflow area horizontally scrollable (or surfaced in an accessible overflow strip/bar) so all menu bar items can actually be reached.

- [ ] **Mouse Tweaks (LinearMouse & Mos subset)**
  - Port only the **LinearMouse** features currently configured/used for the **Razer DeathAdder V2 Pro**.
  - Port only the **Mos** features currently configured/used for the **Razer DeathAdder V2 Pro**.

- [ ] **BlueSnooze**
  - Port BlueSnooze's functionality (disable Bluetooth on sleep, re-enable on wake) into `macTweak`.

- [ ] **Dock Auto-Hide Animation Speed**
  - Add 2 presets:
    - **Default:** standard macOS Dock auto-hide delay and animation speed.
    - **Fast:** current preferred custom speed (`autohide-delay = 0`, `autohide-time-modifier = 0.5`).

- [ ] **Virtual Desktop (Space) Switch Animation Speed**
  - Investigate speeding up the Mission Control / virtual desktop switching animation (the default animation takes ~2 seconds before the target Space becomes interactive).
  - Offer matching presets (**Default** and **Fast**) aligned with the Dock auto-hide speedup above, if feasible on current macOS.
