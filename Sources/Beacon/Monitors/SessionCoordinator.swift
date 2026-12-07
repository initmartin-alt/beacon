import Foundation
import AppKit
import Combine

/// Isolated background polling actor owning both SQLite/rollout monitors.
actor MonitorEngine {
    private let codexMonitor = CodexMonitor()
    private let antigravityMonitor = AntigravityMonitor()
    private var lastCodexItems: [SessionItem] = []
    private var lastAntigravityItems: [SessionItem] = []

    func poll(now: Date, watchCodex: Bool, watchAntigravity: Bool, recencySeconds: TimeInterval?) -> [SessionItem] {
        var collected: [SessionItem] = []
        if watchCodex {
            if let items = codexMonitor.poll(now: now, recencySeconds: recencySeconds) {
                lastCodexItems = items
            }
            collected.append(contentsOf: lastCodexItems)
        } else {
            lastCodexItems = []
        }

        if watchAntigravity {
            if let items = antigravityMonitor.poll(now: now, recencySeconds: recencySeconds) {
                lastAntigravityItems = items
            }
            collected.append(contentsOf: lastAntigravityItems)
        } else {
            lastAntigravityItems = []
        }
        return collected
    }
}

/// Coordinates background polling of both Codex and Antigravity monitors,
/// applies anti-flap stability hysteresis so brief non-atomic DB/file write races never cause
/// sessions to blink in or out, tracks transitions for HDR ignition bloom, and publishes the sorted list.
@MainActor
final class SessionCoordinator: ObservableObject {
    @Published private(set) var sessions: [SessionItem] = []
    @Published private(set) var lastRefresh: Date = Date()

    let settings: AppSettings

    private let engine = MonitorEngine()
    private var pollTimer: Timer?
    private var isPolling = false
    private var hasCompletedInitialPoll = false

    private var previousStatuses: [String: SessionStatus] = [:]
    private var readySinceMap: [String: Date] = [:]

    /// Anti-flap hysteresis state:
    /// - `missCounts[id]`: consecutive polls where a previously displayed real session was absent.
    ///   Must be absent for 2 consecutive polls (~2s) before disappearing, preventing 1-poll flicker!
    /// - `pendingIdleReady[id]`: brand-new idle unread items NOT previously observed running must be
    ///   confirmed across 2 consecutive polls (after initial launch) before entering the list, preventing
    ///   brief DB-vs-annotation timestamp skew flashes.
    private var missCounts: [String: Int] = [:]
    private var lastDisplayedById: [String: SessionItem] = [:]
    private var pendingIdleReadyPolls: [String: Int] = [:]
    /// Ready session IDs that have already triggered auto-expand (prevents re-expanding if user folds manually).
    private var notifiedReadyIds: Set<String> = []

    private var cancellables: Set<AnyCancellable> = []

    var readyCount: Int {
        sessions.filter { $0.status == .ready }.count
    }

    var runningCount: Int {
        sessions.filter { $0.status == .running }.count
    }

    var waitingCount: Int {
        sessions.filter { $0.status == .waiting }.count
    }

    init(settings: AppSettings) {
        self.settings = settings

        settings.$isDemoMode
            .combineLatest(settings.$recencyWindow, settings.$watchCodex, settings.$watchAntigravity)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshNow(bypassDebounce: true)
            }
            .store(in: &cancellables)

        settings.$snoozedSessions
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshNow(bypassDebounce: true)
            }
            .store(in: &cancellables)
    }

    func start() {
        refreshNow(bypassDebounce: true)
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow(bypassDebounce: false)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func refreshNow(bypassDebounce: Bool = false) {
        guard !isPolling else { return }
        isPolling = true

        let watchCodex = settings.watchCodex
        let watchAgy = settings.watchAntigravity
        let recencySeconds = settings.recencyWindow.seconds
        let demoMode = settings.isDemoMode
        let now = Date()
        let engine = self.engine

        Task.detached(priority: .utility) { [weak self] in
            let collected = await engine.poll(
                now: now,
                watchCodex: watchCodex,
                watchAntigravity: watchAgy,
                recencySeconds: recencySeconds
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.applySnapshot(collected, demoMode: demoMode, now: now, bypassDebounce: bypassDebounce)
                self.isPolling = false
            }
        }
    }

    private func applySnapshot(_ rawItems: [SessionItem], demoMode: Bool, now: Date, bypassDebounce: Bool) {
        let unsnoozed = rawItems.filter { !settings.isSnoozed($0) }
        var stabilizedById: [String: SessionItem] = [:]

        // 1. Accept incoming items (with 2-poll confirmation only for sudden unobserved idle unread items)
        var seenPendingIds: Set<String> = []
        for item in unsnoozed {
            missCounts.removeValue(forKey: item.id)

            let alreadyDisplayed = lastDisplayedById[item.id] != nil
            let wasActive = previousStatuses[item.id] == .running || previousStatuses[item.id] == .waiting

            if item.status == .ready && !alreadyDisplayed && !wasActive && hasCompletedInitialPoll && !bypassDebounce {
                seenPendingIds.insert(item.id)
                let count = (pendingIdleReadyPolls[item.id] ?? 0) + 1
                pendingIdleReadyPolls[item.id] = count
                if count < 2 {
                    // Wait 1 extra second to confirm it's a real unread dot, not a transient write skew
                    continue
                }
            }

            stabilizedById[item.id] = item
        }
        pendingIdleReadyPolls = pendingIdleReadyPolls.filter { seenPendingIds.contains($0.key) }

        // 2. Disappearance hysteresis: hold recently displayed real sessions for 1 missed poll (~1s)
        //    unless user explicitly changed filters/snoozed them.
        if !bypassDebounce {
            for (id, prevItem) in lastDisplayedById where !prevItem.isDemo {
                if stabilizedById[id] != nil { continue }

                // Respect explicit user filter toggles or snoozing immediately
                if settings.isSnoozed(prevItem) { continue }
                if prevItem.workbench == .codex && !settings.watchCodex { continue }
                if prevItem.workbench != .codex && !settings.watchAntigravity { continue }

                let misses = (missCounts[id] ?? 0) + 1
                missCounts[id] = misses
                if misses < 2 {
                    stabilizedById[id] = prevItem
                } else {
                    missCounts.removeValue(forKey: id)
                }
            }
        } else {
            missCounts.removeAll()
        }

        let wasInitialPoll = !hasCompletedInitialPoll
        var filtered = Array(stabilizedById.values)
        hasCompletedInitialPoll = true

        if demoMode {
            let demoItems = [
                SessionItem(
                    id: "demo:hdr-ready",
                    rawSessionId: "demo-ready",
                    workbench: .codex,
                    title: "HDR 完成态指示灯预览（未读绿灯）",
                    projectName: "Beacon Preview",
                    status: .ready,
                    updatedAt: now.addingTimeInterval(-8),
                    readySince: readySinceMap["demo:hdr-ready"] ?? now,
                    isDemo: true
                ),
                SessionItem(
                    id: "demo:running",
                    rawSessionId: "demo-running",
                    workbench: .antigravity,
                    title: "运行中呼吸灯预览（执行中）",
                    projectName: "Beacon Preview",
                    status: .running,
                    updatedAt: now,
                    isDemo: true
                )
            ]
            filtered.append(contentsOf: demoItems)
        }

        // Preserve & detect transitions into `.ready` so freshly finished items play ignition bloom
        var nextStatuses: [String: SessionStatus] = [:]
        var nextDisplayed: [String: SessionItem] = [:]
        var enriched: [SessionItem] = []
        enriched.reserveCapacity(filtered.count)

        for var item in filtered {
            nextStatuses[item.id] = item.status
            if item.status == .ready {
                if let existingReadySince = readySinceMap[item.id] {
                    item.readySince = existingReadySince
                } else {
                    let wasActive = previousStatuses[item.id] == .running || previousStatuses[item.id] == .waiting
                    let readyAt = (wasActive || item.isDemo) ? now : item.updatedAt
                    readySinceMap[item.id] = readyAt
                    item.readySince = readyAt
                }
            } else {
                readySinceMap.removeValue(forKey: item.id)
            }
            nextDisplayed[item.id] = item
            enriched.append(item)
        }

        let activeIds = Set(enriched.map(\.id))
        let currentReadyIds = Set(enriched.filter { $0.status == .ready }.map(\.id))

        // Detect newly completed sessions (or freshly enabled demo preview) to auto-expand when collapsed
        let newlyReadyIds = currentReadyIds.subtracting(notifiedReadyIds)
        // Prune IDs that are no longer `.ready` so if the same session runs & completes again later, it will expand again!
        notifiedReadyIds = notifiedReadyIds.intersection(currentReadyIds).union(currentReadyIds)

        readySinceMap = readySinceMap.filter { activeIds.contains($0.key) }
        previousStatuses = nextStatuses
        lastDisplayedById = nextDisplayed

        enriched.sort(by: SessionItem.sortOrder)

        if enriched != self.sessions {
            self.sessions = enriched
            self.lastRefresh = now
        } else if now.timeIntervalSince(self.lastRefresh) >= 5.0 {
            self.lastRefresh = now
        }

        // If collapsed and a new session just finished (or demo preview turned on), proactively bloom open!
        let hasDemoReady = newlyReadyIds.contains(where: { $0.hasPrefix("demo:") })
        if settings.autoExpandOnReady && settings.isCompact && !newlyReadyIds.isEmpty && (!wasInitialPoll || hasDemoReady) {
            settings.isHoverPeeking = false
            settings.isCompact = false
        }
    }

    /// Brings the corresponding AI workbench (Codex or Antigravity) to the foreground.
    func openWorkbench(for item: SessionItem) {
        if item.isDemo {
            settings.isDemoMode = false
            return
        }

        let ws = NSWorkspace.shared
        for bundleId in item.workbench.targetBundleIdentifiers {
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
                running.activate(options: [.activateAllWindows])
                return
            }
            if let appURL = ws.urlForApplication(withBundleIdentifier: bundleId) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                ws.openApplication(at: appURL, configuration: config, completionHandler: nil)
                return
            }
        }
    }

    func snooze(_ item: SessionItem) {
        if item.isDemo {
            settings.isDemoMode = false
            return
        }
        settings.snooze(session: item)
    }
}
