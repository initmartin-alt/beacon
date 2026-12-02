# Beacon

A native macOS **Liquid Droplet / Dynamic Island** status console for monitoring concurrent local **Codex** and **Antigravity** AI sessions — featuring **true hardware-accelerated Metal EDR/HDR luminous green indicator LEDs** that light up the instant a session finishes and automatically clear once you read it.

> 原生 macOS「液态水滴 · 灵动岛」AI 会话指示台：实时聚合本地 **Codex** 与 **Antigravity** 并发会话，任务完成时点亮真正的 **Metal EDR/HDR 硬件级亮绿指示灯**，在原软件已读（小蓝点消失）后自动熄灭清除。

---

## Highlights / 核心特性

- **True Metal EDR / HDR Luminous Green LEDs (`rgba16Float` + `extendedLinearDisplayP3`)**
  - Backed by `CAMetalLayer` with `wantsExtendedDynamicRangeContent = true` and a custom optical micro-LED Metal shader.
  - On Liquid Retina XDR / HDR displays, completed-session indicators emit linear Display P3 green values **above SDR white (1.0×)** — tunable from `1.0×` to `8.0×` in settings, with a built-in live preview mode.
  - Zero-waste rendering: static HDR green LEDs render at **0 FPS / ~0% GPU**, while breathing amber running indicators share a single coalesced low-power clock (~2% CPU, ~75 MB RAM).
- **Zero-Invasive, Exact "Blue Unread Dot" Parity**
  - **Codex**: strictly read-only inspection of `~/.codex/state_5.sqlite` (`threads`, `thread_read_receipts.first_unread_turn`, `projects`) plus bounded 1 MB streaming backward/incremental scanning of `rollout-*.jsonl` (`task_started` / `task_complete` / `turn_aborted`).
  - **Antigravity**: strictly read-only inspection of `~/.gemini/antigravity*/conversation_summaries.db` and `annotations/<id>.pbtxt` (`last_user_view_time`).
  - **Auto-clear**: as long as the unread blue dot remains in Codex or Antigravity, the HDR green LED stays lit and pinned at the top; the moment you read the session in the source app, it clears automatically.
- **Liquid Droplet & Apple Dynamic Island Edge Docking**
  - Built with native **macOS 26+ Liquid Glass** (`.glassEffect()` with graceful dark vibrancy fallback on macOS 14–15) and an animatable `LiquidIslandShape` with concave bezel adhesion fillets.
  - **Magnetic edge docking**: drag near the top menu bar or physical bottom display edge (`y = 0`) to feel surface-tension rubber-band peel, momentum projection, damped spring snap, and trackpad haptic lock.
  - **Auto directional expansion**: anchored at the top edge -> unfolds downward; anchored at the bottom edge -> unfolds upward inside a fixed-size transparent click-through stage (`hitTest` passes all clicks outside the droplet straight through), eliminating window resize drift completely.
  - **Auto-expand on completion**: when collapsed to the compact Dynamic Island pill, any newly completed session automatically blooms the list open to alert you (deduplicated so manually folding back won't nag you).

---

## Requirements / 运行环境

- macOS 14.0+ (Apple Silicon; native **Liquid Glass** activates automatically on macOS 26+)
- Local **Codex** (`~/.codex`) and/or **Antigravity** (`~/.gemini/antigravity*`)
- Optional: Apple Liquid Retina XDR / HDR display for full >1.0× EDR green LED luminance (gracefully adapts on SDR displays)

---

## Download & Install / 安装运行

### Option 1: Prebuilt Release (Recommended)

1. Download `Beacon-v1.0.0-macos-arm64.zip` from [GitHub Releases](https://github.com/initmartin-alt/beacon/releases).
2. Unzip and move `Beacon.app` to `/Applications`.
3. Since the app is ad-hoc signed (not notarized with an Apple Developer ID), if macOS Gatekeeper blocks the first launch, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Beacon.app
   open /Applications/Beacon.app
   ```

### Option 2: Build from Source

Requires Xcode / Swift Command Line Tools (`swift 5.10+`):

```bash
git clone https://github.com/initmartin-alt/beacon.git
cd beacon
chmod +x Scripts/build_app.sh
./Scripts/build_app.sh
open Beacon.app
```

Diagnostic CLI mode (prints live detected sessions & display EDR headroom):

```bash
./Beacon.app/Contents/MacOS/Beacon --dump
```

---

## Architecture / 项目结构

```text
Sources/Beacon/
├── BeaconApp.swift                  # Fixed click-through stage NSPanel, 60fps magnetic spring physics, menu bar item
├── Models/
│   ├── SessionItem.swift            # Unified session model & priority sorting (Ready > Waiting > Running)
│   └── AppSettings.swift            # Persistent preferences (HDR boost, dock edge, recency window, auto-expand)
├── Monitors/
│   ├── SQLiteReader.swift           # Read-only SQLite3 C wrapper with strict SQLITE_DONE verification
│   ├── CodexMonitor.swift           # state_5.sqlite + thread_read_receipts + streaming rollout scanner
│   ├── AntigravityMonitor.swift     # conversation_summaries.db + annotations/*.pbtxt view-time tracker
│   └── SessionCoordinator.swift     # Background polling actor, anti-flap hysteresis, auto-expand trigger
└── Views/
    ├── HDRIndicatorView.swift       # CAMetalLayer rgba16Float EDR/HDR micro-LED shader & shared clock
    ├── LiquidIslandShape.swift      # Animatable concave-ear liquid droplet shape & Liquid Glass surface modifier
    ├── ConsolePanelView.swift       # Dynamic Island compact/expanded console & direct-manipulation drag surface
    ├── SessionRowView.swift         # Crisp session row with hover quick actions & press feedback
    └── SettingsPopoverView.swift    # Live XDR headroom readout, HDR boost slider, quick-dock & filters
```

---

## Privacy & Safety / 隐私与安全

Beacon runs **100% locally** with zero network requests and opens all Codex / Antigravity SQLite databases strictly in **read-only mode** (`SQLITE_OPEN_READONLY`). It never writes to, modifies, or checkpoints your workbench data.

## License

[MIT](./LICENSE)
