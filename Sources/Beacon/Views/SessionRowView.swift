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
                    withAnimation(.easeOut(duration: 0.08)) {
                        isPressed = pressed
                    }
                },
                onClick: onOpen
            )

            HStack(spacing: 8) {
                // Left: Hardware-accelerated Metal HDR/EDR micro-LED (the single signature focal point)
                HDRIndicatorView(
                    state: ledState,
                    hdrBoost: hdrBoost,
                    phase: phaseOffset,
                    readySince: item.readySince
                )
                .frame(width: 28, height: 28)
                .allowsHitTesting(false)

                // Center: Clean typographic hierarchy (Title -> Workbench · Project)
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(item.title)
                        .font(.system(size: 13, weight: item.status == .ready ? .medium : .regular))
                        .foregroundStyle(item.status == .ready ? Color.white.opacity(0.95) : Color.white.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 5) {
                        Text(item.workbench.displayName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.50))

                        if let project = item.displayProjectName {
                            Text("·")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.28))

                            Text(project)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.42))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .allowsHitTesting(false)

                Spacer(minLength: 10)

                // Right: Restrained tabular timestamp or monochrome hover quick actions
                if isHovered {
                    HStack(spacing: 4) {
                        RowHoverActionButton(
                            systemName: "arrow.up.forward",
                            helpText: "切换到 \(item.workbench.displayName)",
                            isProminent: true,
                            action: onOpen
                        )

                        RowHoverActionButton(
                            systemName: "xmark",
                            helpText: "暂时隐藏此条目（下次更新自动恢复）",
                            isProminent: false,
                            action: onSnooze
                        )
                    }
                    .transition(.opacity)
                } else {
                    HStack(spacing: 6) {
                        if item.status == .waiting {
                            Text("等待")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Color(red: 0.98, green: 0.56, blue: 0.34))
                        }

                        Text(item.formattedRelativeTime(relativeTo: now))
                            .font(.system(size: 11, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(
                                item.status == .ready
                                    ? Color.white.opacity(0.54)
                                    : Color.white.opacity(0.36)
                            )
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 16)
        }
        .frame(height: 50)
        .contentShape(Rectangle())
        .background(
            // Frameless at rest (zero card-in-card slop); soft continuous highlight ONLY on hover or press
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(rowHighlightColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
        )
        .scaleEffect(isPressed ? 0.988 : 1.0)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }

    private var rowHighlightColor: Color {
        if isPressed {
            return Color.white.opacity(0.13)
        }
        if isHovered {
            return Color.white.opacity(0.08)
        }
        return Color.clear
    }
}

private struct RowHoverActionButton: View {
    let systemName: String
    let helpText: String
    let isProminent: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: isProminent ? 10 : 9.5, weight: .semibold))
                .foregroundStyle(
                    isHovered
                        ? Color.white.opacity(0.96)
                        : Color.white.opacity(isProminent ? 0.78 : 0.56)
                )
                .frame(width: 24, height: 24)
                .background(
                    Color.white.opacity(isHovered ? 0.18 : 0.09),
                    in: Circle()
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}
