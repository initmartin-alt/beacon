import SwiftUI

struct SettingsPopoverView: View {
    @ObservedObject var settings: AppSettings
    let onDockToTopCenter: () -> Void
    let onDockToBottom: () -> Void
    let onQuit: () -> Void

    private var isHDRCapableScreen: Bool {
        settings.currentScreenPotentialEDR > 1.05 || settings.currentScreenEDRHeadroom > 1.05
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + Live EDR Headroom Badge
            HStack {
                Text("Beacon 设置")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                HStack(spacing: 4) {
                    Circle()
                        .fill(isHDRCapableScreen ? Color.green : Color.secondary)
                        .frame(width: 6, height: 6)
                    Text(isHDRCapableScreen
                         ? String(format: "XDR %.0f×", max(settings.currentScreenEDRHeadroom, settings.currentScreenPotentialEDR))
                         : "SDR 1.0×")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(isHDRCapableScreen ? Color(red: 0.42, green: 0.94, blue: 0.56) : .secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.white.opacity(0.07), in: Capsule())
            }

            if !isHDRCapableScreen {
                Text("当前所在屏幕为 SDR，拖到 MacBook XDR 屏幕即可激发硬件级超亮 HDR 绿灯。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // HDR Green Brightness Control
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("HDR 绿灯亮度")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Text(String(format: "%.1f×", settings.hdrBoost))
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Slider(value: $settings.hdrBoost, in: 1.0...8.0, step: 0.2)
                    .controlSize(.small)

                Toggle("预览 HDR 绿灯与呼吸灯", isOn: $settings.isDemoMode)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11))
            }

            Divider()

            // Dynamic Island Edge Docking
            VStack(alignment: .leading, spacing: 8) {
                Toggle("边缘水滴磁吸（灵动岛吸附）", isOn: $settings.magneticSnap)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))

                Toggle("悬停自动展开（折叠态）", isOn: $settings.hoverToExpand)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))

                Toggle("有会话完成时自动展开列表", isOn: $settings.autoExpandOnReady)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))

                HStack(spacing: 6) {
                    Button(action: onDockToTopCenter) {
                        Label(settings.currentScreenHasNotch ? "吸附到刘海" : "顶部灵动岛", systemImage: "dock.arrow.up.rectangle")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                (settings.dockEdge == .notch || settings.dockEdge == .top) ? Color.white.opacity(0.16) : Color.white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)

                    Button(action: onDockToBottom) {
                        Label("吸附到底部", systemImage: "dock.arrow.down.rectangle")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                settings.dockEdge == .bottom ? Color.white.opacity(0.16) : Color.white.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Recency window + Sources
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("未读绿灯时间范围")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $settings.recencyWindow) {
                        ForEach(UnreadRecencyWindow.allCases) { window in
                            Text(window.label).tag(window)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 96)
                }

                HStack(spacing: 14) {
                    Toggle("Codex", isOn: $settings.watchCodex)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.system(size: 11))

                    Toggle("Antigravity", isOn: $settings.watchAntigravity)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.system(size: 11))
                }
            }

            Divider()

            // Window placement toggles
            VStack(alignment: .leading, spacing: 6) {
                Toggle("始终置顶悬浮", isOn: $settings.alwaysOnTop)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))

                Toggle("在所有桌面空间显示", isOn: $settings.allSpaces)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
            }

            Divider()

            // Footer actions
            HStack {
                if !settings.snoozedSessions.isEmpty {
                    Button("恢复隐藏 (\(settings.snoozedSessions.count))") {
                        settings.clearSnoozed()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Button("退出 Beacon", action: onQuit)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 0.95, green: 0.45, blue: 0.42))
            }
        }
        .padding(14)
        .frame(width: 264)
        .preferredColorScheme(.dark)
    }
}
