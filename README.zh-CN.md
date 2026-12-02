<div align="center">

<img src="docs/assets/icon.png" width="112" height="112" alt="Beacon 应用图标" />

# Beacon

**专为 macOS 打造的「液态水滴 · 灵动岛」AI 会话指示台——实时聚合本地 Codex 与 Antigravity 并发会话，任务完成即点亮真正的硬件级 Metal HDR 亮绿指示灯。**

<p>
  <a href="https://github.com/initmartin-alt/beacon/releases/latest">
    <img src="https://img.shields.io/github/v/release/initmartin-alt/beacon?style=flat-square&color=16c95e&labelColor=16191f" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%7C%20Liquid%20Glass%2026%2B-16191f?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Metal-EDR%20%2F%20HDR%20LED-16191f?style=flat-square&color=16191f&labelColor=16191f" alt="Metal EDR HDR" />
  <img src="https://img.shields.io/badge/零三方依赖-Pure%20Swift-16191f?style=flat-square&logo=swift&logoColor=f05138" alt="Pure Swift" />
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/initmartin-alt/beacon?style=flat-square&color=3a414d&labelColor=16191f" alt="MIT License" />
  </a>
</p>

<p>
  <a href="https://github.com/initmartin-alt/beacon/releases/latest"><strong>下载 v1.0.0</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="#核心特性">核心特性</a>
  &nbsp;&middot;&nbsp;
  <a href="#底层原理与隐私安全">底层原理</a>
  &nbsp;&middot;&nbsp;
  <a href="#安装与构建">安装</a>
  &nbsp;&middot;&nbsp;
  <a href="README.md"><strong>English</strong></a>
</p>

<br />

<img src="docs/assets/hero.webp" width="100%" alt="Beacon macOS 液态水滴灵动岛效果展示" />

</div>

<br />

## 为什么做 Beacon？

当你同时在本地开着五六个 **Codex** 和 **Antigravity** 项目并发跑任务时，很容易在窗口切换里彻底搞混：哪条还在干活、哪条五分钟前早就做完在等你？

**Beacon** 把所有进行中与刚完成的本地会话浓缩成一颗贴在屏幕边缘的**液态玻璃水滴指示台**。会话一做完，条目左侧立即亮起**真正的硬件级 HDR 翡翠绿指示灯**；只要你切回原软件看过该会话（小蓝点消失），列表里的绿灯就会**自动熄灭并清除**。

---

## 指示灯状态语言

<div align="center">
  <img src="docs/assets/states.webp" width="100%" alt="Beacon 四种微 LED 光学状态：完成 HDR 绿灯、运行呼吸琥珀灯、等待确认珊瑚灯、待机哑光" />
</div>

<br />

| 状态 | 灯光表现 | 含义 | 自动清除规则 |
| :--- | :--- | :--- | :--- |
| **Ready（完成未读）** | **硬件级 Metal HDR 亮绿灯**（`> 1.0×` EDR） | 会话已完成，且原软件内未读小蓝点仍在 | 切回 Codex / Antigravity 阅读后自动消除 |
| **Running（运行中）** | 柔和琥珀呼吸灯（单时钟 18 FPS） | 模型正在推理或执行工具 | 完成后自动转为 **Ready** 绿灯并置顶 |
| **Waiting（等待确认）** | 珊瑚橙节奏脉冲灯 | 会话暂停，正在等待用户授权或回复 | 用户操作后恢复为 **Running** |
| **Standby（待机）** | 熄灭哑光钛金灯珠 | 当前无运行中或未读会话 | 安静待机（~0.1% CPU 占用） |

---

## 核心特性

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>真正的硬件级 Metal EDR / HDR 绿灯</h3>
      基于原生 <code>CAMetalLayer</code>（<code>rgba16Float</code> + <code>extendedLinearDisplayP3</code> + <code>wantsExtendedDynamicRangeContent</code>）与自定义光学微 LED 着色器。在 Liquid Retina XDR / HDR 屏幕上发出突破 SDR 白点上限的线性绿光（支持 <code>1.0×–8.0×</code> 实时调节），常亮时 <strong>0 FPS / 几乎 0% GPU 占用</strong>。
    </td>
    <td width="50%" valign="top">
      <h3>1:1 同步原软件「未读小蓝点」</h3>
      纯只读监测本地会话状态，零侵入、不改配置。只要 Codex 或 Antigravity 里的未读蓝点还在，列表就保持 HDR 亮绿置顶；你在原软件点开看过后，自动丝滑消失。
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>Liquid Glass 水滴感 + 灵动岛边缘磁吸</h3>
      在 macOS 26+ 原生启用 <code>.glassEffect()</code> 液态玻璃（macOS 14–15 自动优雅降级为暗色磨砂），拖拽接近屏幕顶边或物理底边（<code>y = 0</code>）时，边角实时拉出内凹水滴吸附耳，支持表面张力橡皮筋拉脱、惯性动量投射、弹簧吸边与触控板微震反馈。
    </td>
    <td width="50%" valign="top">
      <h3>上下边缘自动定方向 + 完成主动弹出</h3>
      采用固定尺寸透明穿透舞台（水滴外 100% 鼠标穿透），窗口尺寸永不抖动漂移。贴顶向下展开、贴底（直接融在 Dock 旁物理底边）向上展开；折叠态下有新会话完成会自动弹性绽放提醒你。
    </td>
  </tr>
</table>

---

## 安装与构建

### 方式一：直接下载预编译版本（Apple Silicon · macOS 14+）

1. 前往 [**GitHub Releases**](https://github.com/initmartin-alt/beacon/releases/latest) 下载 `Beacon-v1.0.0-macos-arm64.zip`。
2. 解压并将 `Beacon.app` 拖入 `/Applications`。
3. 由于采用开源本地签名（未经过 Apple Developer 公证），首次打开若遇到系统安全提示，在终端执行一次即可：

```bash
xattr -dr com.apple.quarantine /Applications/Beacon.app
open /Applications/Beacon.app
```

> [!TIP]
> **立刻试灯**：点水滴上的设置滑块图标（或右键顶部菜单栏图标）开启 **「预览 HDR 绿灯与呼吸灯」**。如果你同时外接了 SDR 显示器和 MacBook Pro，直接把水滴拖到 MacBook 内置 **Liquid Retina XDR** 屏幕上即可激发突破 SDR 上限的超亮真 HDR 绿光。

### 方式二：源码一键编译

零第三方依赖，装有 Xcode Command Line Tools（Swift 5.10+）即可在 ~4 秒内打包出完整 `.app`：

```bash
git clone https://github.com/initmartin-alt/beacon.git
cd beacon
chmod +x Scripts/build_app.sh
./Scripts/build_app.sh
open Beacon.app
```

---

## 底层原理与隐私安全

Beacon **100% 纯本地运行**、**零网络请求**，所有 SQLite 均以严格只读模式（`SQLITE_OPEN_READONLY`）打开，配合 `SQLITE_DONE` 完整性校验、大日志 1 MB 分块倒序流式扫描与双轮防抖稳态机制，绝不干扰或锁定你的工作台数据库。

```mermaid
flowchart LR
  subgraph Workbenches["本地工作台数据源（纯只读）"]
    C1["Codex\n~/.codex/state_5.sqlite\nthread_read_receipts + rollout-*.jsonl"]
    A1["Antigravity (App / IDE / CLI)\n~/.gemini/antigravity*/conversation_summaries.db\n+ annotations/*.pbtxt"]
  end

  subgraph Core["Beacon 引擎（~2% CPU · ~75 MB 内存）"]
    M["MonitorEngine Actor\n1s 轮询 · 1MB 流式尾扫\n分库锁竞争快照保护"]
    S["SessionCoordinator\n双轮防抖稳态 · 完成自动展开"]
  end

  subgraph UI["液态水滴舞台"]
    G["Liquid Glass 灵动岛\n顶部/底部物理磁吸弹簧"]
    H["Metal CAMetalLayer\nrgba16Float 广色域 HDR 绿灯"]
  end

  C1 --> M
  A1 --> M
  M --> S
  S --> G
  S --> H
```

| 工作台 | 运行中判定 | 完成未读（亮 HDR 绿灯） | 已读自动清除 |
| :--- | :--- | :--- | :--- |
| **Codex** | `rollout-*.jsonl` 最新事件为 `task_started` | `thread_read_receipts.first_unread_turn` 非空 | 原软件读完后 `first_unread_turn` 归为 `NULL` |
| **Antigravity** | `status == CASCADE_RUN_STATUS_RUNNING` 或 `not_fully_idle != 0` | `CASCADE_RUN_STATUS_IDLE` 且 `last_modified_time > last_user_view_time` | `annotations/<id>.pbtxt` 中 `last_user_view_time` 追平 |

<details>
<summary><strong>命令行诊断模式与代码结构</strong></summary>

<br />

在终端查看实时识别到的会话和各屏幕的 EDR 硬件峰值动态范围：

```bash
./Beacon.app/Contents/MacOS/Beacon --dump
```

```text
Sources/Beacon/
├── BeaconApp.swift                  # 固定透明穿透舞台 NSPanel、60fps 磁吸弹簧物理与菜单栏
├── Models/
│   ├── SessionItem.swift            # 统一会话模型与优先级排序（Ready > Waiting > Running）
│   └── AppSettings.swift            # 持久化配置（HDR 亮度、停靠边缘、未读时间窗、自动展开）
├── Monitors/
│   ├── SQLiteReader.swift           # 严格只读 SQLite3 C 封装与 SQLITE_DONE 锁竞争校验
│   ├── CodexMonitor.swift           # state_5.sqlite + thread_read_receipts + 1MB 分块尾扫
│   ├── AntigravityMonitor.swift     # conversation_summaries.db + annotations/*.pbtxt 视图时间缓存
│   └── SessionCoordinator.swift     # 后台轮询 Actor、防抖稳态与完成自动展开触发器
└── Views/
    ├── HDRIndicatorView.swift       # CAMetalLayer rgba16Float EDR/HDR 微 LED 着色器与共享时钟
    ├── LiquidIslandShape.swift      # 可动画内凹吸附耳水滴路径与 Liquid Glass 材质封装
    ├── ConsolePanelView.swift       # 灵动岛展开/收起控制台与直接手势拖拽层
    ├── SessionRowView.swift         # 会话列表行、悬停快捷操作与按压微反馈
    └── SettingsPopoverView.swift    # 实时 XDR 动态范围读数、HDR 亮度滑块与快捷停靠设置
```

</details>

---

## Roadmap

- [ ] 点击列表条目直接深度跳转到对应的具体会话窗口
- [ ] 提供 Homebrew Cask 一键安装源
- [ ] 扩展支持 Claude Code / Cursor 本地会话监听
- [ ] 内置原生 `SMAppService` 开机自启开关

---

<div align="center">

如果 Beacon 帮你管好了满屏并发的 AI 会话，欢迎点一颗 **Star** 支持！

<sub>使用 Swift · SwiftUI · AppKit · Metal 构建 &middot; 基于 <a href="LICENSE">MIT 协议</a>开源</sub>

</div>
