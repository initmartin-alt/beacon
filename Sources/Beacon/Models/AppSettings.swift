import Foundation
import Combine

enum UnreadRecencyWindow: String, CaseIterable, Identifiable {
    case last6Hours = "6h"
    case last24Hours = "24h"
    case last7Days = "7d"
    case allUnread = "all"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .last6Hours: return "近 6 小时"
        case .last24Hours: return "近 24 小时"
        case .last7Days: return "近 7 天"
        case .allUnread: return "全部未读"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .last6Hours: return 6 * 3600
        case .last24Hours: return 24 * 3600
        case .last7Days: return 7 * 24 * 3600
        case .allUnread: return nil
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let hdrBoost = "beacon.hdrBoost"
        static let alwaysOnTop = "beacon.alwaysOnTop"
        static let allSpaces = "beacon.allSpaces"
        static let isCompact = "beacon.isCompact"
        static let autoExpandOnReady = "beacon.autoExpandOnReady"
        static let hoverToExpand = "beacon.hoverToExpand"
        static let recencyWindow = "beacon.recencyWindow"
        static let magneticSnap = "beacon.magneticSnap"
        static let dockEdge = "beacon.v2.dockEdge"
        static let stageCenterX = "beacon.v2.stageCenterX"
        static let stageAnchorY = "beacon.v2.stageAnchorY"
        static let expandsUpward = "beacon.v2.expandsUpward"
        static let hasSavedStage = "beacon.v2.hasSavedStage"
        static let watchCodex = "beacon.watchCodex"
        static let watchAntigravity = "beacon.watchAntigravity"
    }

    /// Target linear EDR boost multiplier for the completed green LED (1.0 = SDR, 3.0–6.0 = vivid HDR on XDR displays).
    @Published var hdrBoost: Double {
        didSet { defaults.set(hdrBoost, forKey: Keys.hdrBoost) }
    }

    @Published var alwaysOnTop: Bool {
        didSet { defaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop) }
    }

    @Published var allSpaces: Bool {
        didSet { defaults.set(allSpaces, forKey: Keys.allSpaces) }
    }

    @Published var isCompact: Bool {
        didSet { defaults.set(isCompact, forKey: Keys.isCompact) }
    }

    /// Automatically bloom open from compact pill mode whenever a new session finishes (HDR green).
    @Published var autoExpandOnReady: Bool {
        didSet { defaults.set(autoExpandOnReady, forKey: Keys.autoExpandOnReady) }
    }

    /// Hovering over the collapsed Dynamic Island pill temporarily peeks the full list open,
    /// and folds smoothly back when the pointer moves away.
    @Published var hoverToExpand: Bool {
        didSet { defaults.set(hoverToExpand, forKey: Keys.hoverToExpand) }
    }

    /// Ephemeral hover-peek state active while `isCompact == true` and pointer is hovering the droplet.
    @Published var isHoverPeeking: Bool = false

    /// Ephemeral flag tracking whether the Settings popover is open (pauses hover auto-collapse).
    @Published var isSettingsPopoverOpen: Bool = false

    /// Effective visual state: expanded if pinned open (`!isCompact`) OR temporarily hover-peeking.
    var isVisuallyCompact: Bool {
        isCompact && !isHoverPeeking
    }

    @Published var magneticSnap: Bool {
        didSet { defaults.set(magneticSnap, forKey: Keys.magneticSnap) }
    }

    @Published var recencyWindow: UnreadRecencyWindow {
        didSet { defaults.set(recencyWindow.rawValue, forKey: Keys.recencyWindow) }
    }

    @Published var watchCodex: Bool {
        didSet { defaults.set(watchCodex, forKey: Keys.watchCodex) }
    }

    @Published var watchAntigravity: Bool {
        didSet { defaults.set(watchAntigravity, forKey: Keys.watchAntigravity) }
    }

    /// Current magnetic dock edge (`.top`, `.bottom`, or `.floating`)
    @Published var dockEdge: DockEdge {
        didSet { defaults.set(dockEdge.rawValue, forKey: Keys.dockEdge) }
    }

    /// Live liquid adhesion factor (0.0 = convex floating pill, 1.0 = fused to screen edge with concave ears)
    @Published var adhesion: CGFloat = 1.0

    /// Subtle elastic drag stretch while pulling near or away from an edge
    @Published var isDragging: Bool = false

    /// Automatically true when docked at `.bottom` (or floating in the lower half) so list unfolds UPWARD.
    @Published var expandsUpward: Bool {
        didSet { defaults.set(expandsUpward, forKey: Keys.expandsUpward) }
    }

    /// Ephemeral preview mode so the user can test HDR brightness anytime.
    @Published var isDemoMode: Bool = false

    /// Current screen's real EDR headroom & potential headroom reported by AppKit (updated dynamically).
    @Published var currentScreenEDRHeadroom: CGFloat = 1.0
    @Published var currentScreenPotentialEDR: CGFloat = 1.0
    @Published var currentScreenName: String = ""

    /// Hardware camera notch dimensions on the current screen (e.g. 185×32pt on 14" MacBook Pro).
    @Published var currentScreenHasNotch: Bool = false
    @Published var currentScreenNotchWidth: CGFloat = 185
    @Published var currentScreenNotchHeight: CGFloat = 32

    /// Temporarily snoozed session IDs mapped to the `updatedAt` timestamp at which they were hidden.
    @Published var snoozedSessions: [String: Date] = [:]

    private init() {
        let savedBoost = defaults.object(forKey: Keys.hdrBoost) as? Double
        self.hdrBoost = savedBoost ?? 4.5

        let savedPin = defaults.object(forKey: Keys.alwaysOnTop) as? Bool
        self.alwaysOnTop = savedPin ?? true

        let savedSpaces = defaults.object(forKey: Keys.allSpaces) as? Bool
        self.allSpaces = savedSpaces ?? true

        let savedCompact = defaults.object(forKey: Keys.isCompact) as? Bool
        self.isCompact = savedCompact ?? false

        let savedAutoExpand = defaults.object(forKey: Keys.autoExpandOnReady) as? Bool
        self.autoExpandOnReady = savedAutoExpand ?? true

        let savedHoverExpand = defaults.object(forKey: Keys.hoverToExpand) as? Bool
        self.hoverToExpand = savedHoverExpand ?? true

        let savedSnap = defaults.object(forKey: Keys.magneticSnap) as? Bool
        self.magneticSnap = savedSnap ?? true

        let savedRecency = defaults.string(forKey: Keys.recencyWindow).flatMap(UnreadRecencyWindow.init(rawValue:))
        self.recencyWindow = savedRecency ?? .last24Hours

        let savedCodex = defaults.object(forKey: Keys.watchCodex) as? Bool
        self.watchCodex = savedCodex ?? true

        let savedAgy = defaults.object(forKey: Keys.watchAntigravity) as? Bool
        self.watchAntigravity = savedAgy ?? true

        let savedEdge = defaults.string(forKey: Keys.dockEdge).flatMap(DockEdge.init(rawValue:)) ?? .top
        self.dockEdge = savedEdge
        self.adhesion = (savedEdge == .floating) ? 0.0 : 1.0

        let savedUpward = defaults.object(forKey: Keys.expandsUpward) as? Bool
        self.expandsUpward = savedUpward ?? (savedEdge == .bottom)
    }

    struct SavedStagePlacement {
        let centerX: CGFloat
        let anchorY: CGFloat
        let dockEdge: DockEdge
        let expandsUpward: Bool
    }

    var savedStagePlacement: SavedStagePlacement? {
        guard defaults.bool(forKey: Keys.hasSavedStage) else { return nil }
        let edge = defaults.string(forKey: Keys.dockEdge).flatMap(DockEdge.init(rawValue:)) ?? .top
        return SavedStagePlacement(
            centerX: CGFloat(defaults.double(forKey: Keys.stageCenterX)),
            anchorY: CGFloat(defaults.double(forKey: Keys.stageAnchorY)),
            dockEdge: edge,
            expandsUpward: defaults.bool(forKey: Keys.expandsUpward)
        )
    }

    func saveStagePlacement(centerX: CGFloat, anchorY: CGFloat, dockEdge: DockEdge, expandsUpward: Bool) {
        defaults.set(true, forKey: Keys.hasSavedStage)
        defaults.set(Double(centerX), forKey: Keys.stageCenterX)
        defaults.set(Double(anchorY), forKey: Keys.stageAnchorY)
        defaults.set(dockEdge.rawValue, forKey: Keys.dockEdge)
        defaults.set(expandsUpward, forKey: Keys.expandsUpward)
    }

    func snooze(session: SessionItem) {
        snoozedSessions[session.id] = session.updatedAt
    }

    func clearSnoozed() {
        snoozedSessions.removeAll()
    }

    func isSnoozed(_ session: SessionItem) -> Bool {
        guard let snoozedAt = snoozedSessions[session.id] else { return false }
        if session.updatedAt.timeIntervalSince(snoozedAt) > 1.0 {
            return false
        }
        return true
    }
}
