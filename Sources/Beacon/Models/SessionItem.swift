import Foundation

enum WorkbenchKind: String, CaseIterable, Codable, Sendable {
    case codex
    case antigravity
    case antigravityIDE
    case antigravityCLI

    var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .antigravityIDE: return "Antigravity IDE"
        case .antigravityCLI: return "Antigravity CLI"
        }
    }

    var shortTag: String {
        switch self {
        case .codex: return "CDX"
        case .antigravity: return "AGY"
        case .antigravityIDE: return "IDE"
        case .antigravityCLI: return "CLI"
        }
    }

    var targetBundleIdentifiers: [String] {
        switch self {
        case .codex:
            return ["com.openai.codex", "com.openai.chat"]
        case .antigravity:
            return ["com.google.antigravity"]
        case .antigravityIDE:
            return ["com.google.antigravity-ide", "com.google.antigravity"]
        case .antigravityCLI:
            return ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty"]
        }
    }
}

enum SessionStatus: Int, Comparable, Codable, Sendable {
    /// Finished and unread (blue dot active in source app) -> Blazing HDR bright green LED
    case ready = 0
    /// Paused awaiting user approval / question -> Crisp amber-coral pulse
    case waiting = 1
    /// Actively executing / generating -> Calm breathing amber LED
    case running = 2

    static func < (lhs: SessionStatus, rhs: SessionStatus) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct SessionItem: Identifiable, Equatable, Sendable {
    /// Stable unique ID: "<workbench>:<sessionId>"
    let id: String
    let rawSessionId: String
    let workbench: WorkbenchKind
    let title: String
    let projectName: String?
    let status: SessionStatus
    /// Timestamp of latest activity (running step or completion time)
    let updatedAt: Date
    /// Timestamp when this session entered `.ready` (used for ignition flash & ordering)
    var readySince: Date?
    /// True when this session is a synthetic preview entry from Settings
    var isDemo: Bool = false

    /// Clean display name for project folders (strips cosmetic leading `#` / `## ` sorting prefixes).
    var displayProjectName: String? {
        guard let raw = projectName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        var cleaned = raw
        while cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? raw : cleaned
    }

    /// Sort priority: Ready (HDR Green) first, then Waiting, then Running; newest first within each group.
    static func sortOrder(_ lhs: SessionItem, _ rhs: SessionItem) -> Bool {
        if lhs.status != rhs.status {
            return lhs.status < rhs.status
        }
        return lhs.updatedAt > rhs.updatedAt
    }

    func formattedRelativeTime(relativeTo now: Date) -> String {
        let delta = max(0, Int(now.timeIntervalSince(updatedAt)))
        if delta < 15 { return "now" }
        if delta < 60 { return "\(delta)s" }
        let minutes = delta / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }
}
