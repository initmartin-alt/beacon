import SwiftUI

struct SessionRowView: View {
    let item: SessionItem
    let hdrBoost: Double
    let now: Date
    let dragCallbacks: DragInteractionCallbacks
    let onOpen: () -> Void
    let onSnooze: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    private var ledState: LEDVisualState {
        switch item.status {
        case .ready: return .ready
        case .waiting: return .waiting
        case .running: return .running
        }
    }

    /// Deterministic phase offset per session so multiple running LEDs breathe organically out of lockstep.
    private var phaseOffset: Float {
        let hash = item.id.utf8.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) }
        return Float(hash % 628) / 100.0
    }

    var body: some View {
        ZStack {
            // Native drag-or-click surface: dragging moves the droplet with live magnetic physics; clean click opens workbench
            MagneticDragSurface(
                callbacks: dragCallbacks,
                onPressChanged: { pressed in
                    withAnimation(.easeOut(duration: 0.09)) {
                        isPressed = pressed
                    }
                },
                onClick: onOpen
            )

            HStack(spacing: 8) {
                // Left: Hardware-accelerated Metal HDR/EDR micro-LED
                HDRIndicatorView(
                    state: ledState,
                    hdrBoost: hdrBoost,
                    phase: phaseOffset,
                    readySince: item.readySince
                )
                .frame(width: 26, height: 26)
                .allowsHitTesting(false)

                // Center: Session Title + Workbench & Project metadata
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: item.status == .ready ? .semibold : .medium))
                        .foregroundStyle(item.status == .ready ? Color(white: 0.98) : Color(white: 0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 5) {
                        Text(item.workbench.displayName)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(white: 0.58))

                        if let project = item.projectName, !project.isEmpty {
                            Text("·")
                                .font(.system(size: 10))
                                .foregroundStyle(Color(white: 0.36))
                            Text(project)
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(Color(white: 0.48))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .allowsHitTesting(false)

                Spacer(minLength: 8)

                // Right: Relative timestamp or hover quick actions
                if isHovered {
                    HStack(spacing: 4) {
                        Button(action: onOpen) {
                            Image(systemName: "arrow.up.forward")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(white: 0.86))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.11), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("切换到 \(item.workbench.displayName)")

                        Button(action: onSnooze) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color(white: 0.62))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("暂时隐藏此条目（下次更新自动恢复）")
                    }
                } else {
                    HStack(spacing: 5) {
                        if item.status == .waiting {
                            Text("WAIT")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(red: 0.98, green: 0.50, blue: 0.24))
                        }
                        Text(item.formattedRelativeTime(relativeTo: now))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(item.status == .ready ? Color(red: 0.44, green: 0.96, blue: 0.58) : Color(white: 0.48))
                    }
                    .allowsHitTesting(false)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(rowBackgroundColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
        )
        .scaleEffect(isPressed ? 0.985 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var rowBackgroundColor: Color {
        if isPressed {
            return Color.white.opacity(0.12)
        }
        if isHovered {
            return Color.white.opacity(0.085)
        }
        if item.status == .ready {
            return Color(red: 0.06, green: 0.34, blue: 0.15).opacity(0.20)
        }
        return Color.clear
    }
}
