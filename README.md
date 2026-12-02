<div align="center">

# PulseRun

**A lightweight, single-file macOS menu bar CPU companion & dark cockpit telemetry monitor.**

<p>
  <img src="assets/duo-live.gif" alt="PulseRun Duo Live preview — Khn & Klek" width="440" />
</p>

![macOS](https://img.shields.io/badge/macOS-13%2B-111317?style=flat-square&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-Native%20Single%20File-F05138?style=flat-square&logo=swift&logoColor=white)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-2ECC71?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-8C929F?style=flat-square)

*100% native Swift + SwiftUI + AppKit · Zero external assets · Zero telemetry · Zero ads*

</div>

---

## Why PulseRun?

Sometimes you just want an animated little companion jamming in your macOS menu bar whose tempo speeds up as your CPU works harder — **plus** a genuinely useful dark cockpit telemetry panel when you click it.

All sprites are procedurally rendered in Retina vector CoreGraphics at startup (zero image files, zero per-frame allocations) and sampled directly via native macOS Mach/IOKit kernel APIs.

---

## Features

- **8 Switchable Menu Bar Companions**:
  - **Khn**, **Klek**, and **Duo Live** — smooth 24-frame rhythmic drumming & double-neck guitar animations *(unofficial fan-art tribute to **Angine de Poitrine**)*
  - **Sigil ST** — pulsing geometric rune sigil with expanding aura shifting from silver → gold → crimson as CPU climbs *(unofficial fan-art tribute to **Sleep Token**)*
  - **Cat** *(curls up and naps with a `z` below 3.5% CPU)*
  - **Dog**
  - **Runner**
  - **Fastback Car** *(with animated speed lines)*
- **Adaptive Tempo**: gentle idle cadence when your Mac is resting, smoothly accelerating up to full frenzy under heavy CPU load.
- **Dark Minimalist Cockpit Popover**:
  - Live **CPU sparkline** & load average
  - **RAM**, **Swap**, **Battery**, and automatic **Mac chip** readout (`Apple M1`–`M5`, Intel, etc.)
  - **Top 5 Processes** sortable by **CPU** or **RAM** *(sampled only while the popover is open — zero background polling)*
  - Optional `%` readout in the menu bar & 1-click **Launch at Login**
- **Auditable & Lightweight**: everything lives in a single readable file ([`src/main.swift`](src/main.swift)), ~480 KB compiled binary, no special permissions required.

---

## Quick Install (macOS)

Requires Xcode Command Line Tools (`xcode-select --install` if not already installed):

```bash
git clone https://github.com/cma-sudo/PulseRun.git
cd PulseRun
./build.sh --install
```

To only build into `./dist/PulseRun.app` without installing:

```bash
./build.sh
```

> **Note:** PulseRun is compiled locally and ad-hoc signed (`codesign --sign -`). No Apple Developer certificate or Gatekeeper bypass is needed when you build from source on your own Mac.

---

## Uninstall

1. Quit **PulseRun** from the menu bar gear menu (⚙️ → *Quit PulseRun*).
2. Remove `/Applications/PulseRun.app` (and `~/Library/LaunchAgents/io.github.cmasudo.pulserun.plist` if Launch at Login was enabled).

---

## Credits & Tribute

The **Khn**, **Klek**, **Duo Live**, and **Sigil ST** menu bar animations are unofficial, non-commercial fan-art tributes inspired by the visual universes of **[Angine de Poitrine](https://en.wikipedia.org/wiki/Angine_de_Poitrine_(band))** and **Sleep Token**. Go listen to them!

---

## License

[MIT License](LICENSE) — free to use, fork, and customize.
