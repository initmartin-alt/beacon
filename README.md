<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="Beacon App Icon" />

# Beacon

**A native macOS Liquid Glass Dynamic Island console for concurrent Codex & Antigravity AI sessions — powered by true hardware Metal EDR/HDR green LEDs.**

<p>
  <a href="https://github.com/initmartin-alt/beacon/releases/latest">
    <img src="https://img.shields.io/github/v/release/initmartin-alt/beacon?style=flat-square&color=16c95e&labelColor=16191f" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%7C%20Liquid%20Glass%2026%2B-16191f?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Metal-EDR%20%2F%20HDR%20LED-16191f?style=flat-square&color=16191f&labelColor=16191f" alt="Metal EDR HDR" />
  <img src="https://img.shields.io/badge/Zero%20Deps-Pure%20Swift-16191f?style=flat-square&logo=swift&logoColor=f05138" alt="Pure Swift" />
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/initmartin-alt/beacon?style=flat-square&color=3a414d&labelColor=16191f" alt="MIT License" />
  </a>
</p>

<p>
  <a href="https://github.com/initmartin-alt/beacon/releases/latest"><strong>Download v1.0.0</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="#features">Features</a>
  &nbsp;&middot;&nbsp;
  <a href="#how-it-works">How It Works</a>
  &nbsp;&middot;&nbsp;
  <a href="#installation">Install</a>
  &nbsp;&middot;&nbsp;
  <a href="README.zh-CN.md"><strong>简体中文</strong></a>
</p>

<br />

<img src="docs/assets/hero.webp" width="100%" alt="Beacon Liquid Droplet Dynamic Island showcase on macOS" />

</div>

<br />

## Why Beacon?

When you run 4–10 parallel **Codex** and **Antigravity** sessions across different projects, you constantly lose track of which agent is still working and which one quietly finished five minutes ago.

**Beacon** distills every active and newly finished local session into one calm, always-glanceable **Liquid Glass droplet** docked to your screen edge. The moment an agent finishes a turn, its indicator ignites into a **true hardware HDR emerald green LED** — and automatically clears itself the instant you read that session back in Codex or Antigravity.

---

## LED Signal Language

<div align="center">
  <img src="docs/assets/states.webp" width="100%" alt="Beacon optical LED states: Ready HDR Green, Running Amber, Waiting Coral, Standby Matte" />
</div>

<br />

| State | Visual Signal | Meaning | Auto-Clear Rule |
| :--- | :--- | :--- | :--- |
| **Ready** | **Blazing Metal HDR Green** (`> 1.0×` EDR) | Task finished & unread blue dot is active | Clears automatically when read in Codex / Antigravity |
| **Running** | Calm breathing amber (18 FPS shared clock) | Agent is generating or executing tools | Promotes to **Ready** on completion, or clears if viewed live |
| **Waiting** | Rhythmic coral-amber pulse | Agent is paused awaiting approval or input | Resumes to **Running** once answered |
| **Standby** | Unlit matte diode | Zero active or unread sessions | Folds silently out of your way (~0.1% CPU) |

---

## Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Hardware Metal EDR / HDR LEDs</h3>
      Rendered via native <code>CAMetalLayer</code> (<code>rgba16Float</code> + <code>extendedLinearDisplayP3</code> + <code>wantsExtendedDynamicRangeContent</code>). On Liquid Retina XDR &amp; HDR monitors, completed green LEDs shine brighter than SDR white (tunable <code>1.0×–8.0×</code>) while drawing <strong>0 FPS / ~0% GPU</strong> once lit.
    </td>
    <td width="50%" valign="top">
      <h3>Exact "Blue Unread Dot" Parity</h3>
      Strictly read-only local sync with both workbenches. As long as Codex or Antigravity shows an unread blue dot, Beacon keeps that row pinned at the top with an HDR green light — and removes it automatically once you read it.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Liquid Glass &amp; Dynamic Island Physics</h3>
      Uses native macOS 26+ <code>.glassEffect()</code> (with dark vibrancy fallback on macOS 14–15) and an animatable concave-ear droplet silhouette. Drag toward the top menu bar or physical bottom bezel (<code>y = 0</code>) for rubber-band surface tension, momentum projection, damped spring snap, and haptic lock.
    </td>
    <td width="50%" valign="top">
      <h3>Smart Directional &amp; Auto-Expand</h3>
      Lives inside a fixed transparent click-through stage so expanding or collapsing never drifts by a single pixel. Docks flush to top (expands downward) or bottom beside the Dock (expands upward), and automatically blooms open from collapsed pill mode whenever a new session finishes.
    </td>
  </tr>
</table>

---

## Installation

### Download Prebuilt App (Apple Silicon · macOS 14+)

1. Grab **`Beacon-v1.0.0-macos-arm64.zip`** from [**GitHub Releases**](https://github.com/initmartin-alt/beacon/releases/latest).
2. Unzip and drag **`Beacon.app`** into `/Applications`.
3. Because this release is ad-hoc signed (not notarized with an Apple Developer ID), if macOS Gatekeeper warns on first open, clear the quarantine flag once:

```bash
xattr -dr com.apple.quarantine /Applications/Beacon.app
open /Applications/Beacon.app
```

> [!TIP]
> **Testing the HDR green LED right away:** Click the sliders icon on the droplet (or right-click the menu bar icon) and toggle **Preview HDR Green**. If you use an external SDR monitor alongside a MacBook Pro, drag Beacon onto the built-in **Liquid Retina XDR** screen to see real >1.0× EDR luminance kick in automatically.

### Build from Source

Zero external packages — builds cleanly in ~4 seconds with Xcode Command Line Tools (`Swift 5.10+`):

```bash
git clone https://github.com/initmartin-alt/beacon.git
cd beacon
chmod +x Scripts/build_app.sh
./Scripts/build_app.sh
open Beacon.app
```

---

## How It Works

Beacon runs **100% locally** with **zero network calls** and **zero database writes**. Every SQLite connection uses `SQLITE_OPEN_READONLY` with strict `SQLITE_DONE` completion checks and anti-flap hysteresis so concurrent WAL checkpoints never cause flicker.

```mermaid
flowchart LR
  subgraph Workbenches["Local Workbenches (Strictly Read-Only)"]
    C1["Codex\n~/.codex/state_5.sqlite\nthread_read_receipts + rollout-*.jsonl"]
    A1["Antigravity (App / IDE / CLI)\n~/.gemini/antigravity*/conversation_summaries.db\n+ annotations/*.pbtxt"]
  end

  subgraph Core["Beacon Engine (~2% CPU · ~75 MB RAM)"]
    M["MonitorEngine Actor\n1s Poll · 1MB Streaming Rollout Tail\nPer-Root Lock Recovery"]
    S["SessionCoordinator\nAnti-Flap Hysteresis · Auto-Expand"]
  end

  subgraph UI["Liquid Droplet Stage"]
    G["Liquid Glass Island\nTop/Bottom Magnetic Spring Physics"]
    H["Metal CAMetalLayer\nrgba16Float Extended Linear P3 HDR LED"]
  end

  C1 --> M
  A1 --> M
  M --> S
  S --> G
  S --> H
```

| Workbench | Running Signal | Unread "Done" (Blue Dot) Signal | Read / Auto-Clear Signal |
| :--- | :--- | :--- | :--- |
| **Codex** | Latest `event_msg` in `rollout-*.jsonl` is `task_started` | `thread_read_receipts.first_unread_turn IS NOT NULL` | `first_unread_turn` returns to `NULL` |
| **Antigravity** | `status == CASCADE_RUN_STATUS_RUNNING` or `not_fully_idle != 0` | `CASCADE_RUN_STATUS_IDLE` & `last_modified_time > last_user_view_time` | `annotations/<id>.pbtxt` `last_user_view_time` catches up |

<details>
<summary><strong>CLI Diagnostics &amp; Project Structure</strong></summary>

<br />

Inspect live detected sessions and real display EDR headroom from Terminal:

```bash
./Beacon.app/Contents/MacOS/Beacon --dump
```

```text
Sources/Beacon/
├── BeaconApp.swift                  # Click-through stage NSPanel, 60fps magnetic spring physics, menu bar item
├── Models/
│   ├── SessionItem.swift            # Unified session model & priority sorting (Ready > Waiting > Running)
│   └── AppSettings.swift            # Persistent preferences (HDR boost, dock edge, recency window, auto-expand)
├── Monitors/
│   ├── SQLiteReader.swift           # Read-only SQLite3 C wrapper with strict SQLITE_DONE verification
│   ├── CodexMonitor.swift           # state_5.sqlite + thread_read_receipts + 1MB streaming backward rollout scanner
│   ├── AntigravityMonitor.swift     # conversation_summaries.db + annotations/*.pbtxt cached view-time tracker
│   └── SessionCoordinator.swift     # Background polling actor, anti-flap hysteresis & auto-expand trigger
└── Views/
    ├── HDRIndicatorView.swift       # CAMetalLayer rgba16Float EDR/HDR micro-LED shader & shared 18fps clock
    ├── LiquidIslandShape.swift      # Animatable concave-ear liquid droplet shape & Liquid Glass modifier
    ├── ConsolePanelView.swift       # Dynamic Island compact/expanded UI & direct-manipulation drag surface
    ├── SessionRowView.swift         # Crisp session rows with hover actions & press-down feedback
    └── SettingsPopoverView.swift    # Live XDR headroom badge, HDR brightness slider, quick-dock & filters
```

</details>

---

## Roadmap

- [ ] Deep-link directly to specific Codex / Antigravity conversations on row click
- [ ] Optional Homebrew Cask formula (`brew install --cask beacon`)
- [ ] Optional Claude Code / Cursor local session adapters
- [ ] Launch at Login native `SMAppService` toggle

---

<div align="center">

If Beacon keeps your parallel AI sessions calm and under control, consider giving it a **Star**!

<sub>Built with Swift, SwiftUI, AppKit &amp; Metal &middot; Licensed under <a href="LICENSE">MIT</a></sub>

</div>
