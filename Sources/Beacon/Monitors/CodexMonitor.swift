import Foundation
import AppKit

/// Monitors local Codex (Desktop / VS Code / CLI) sessions via read-only inspection of:
///   - ~/.codex/state_5.sqlite (`threads`, `thread_read_receipts`, `projects`)
///   - Low-memory streaming incremental scanning of active `rollout-*.jsonl` files for exact
///     `task_started` / `task_complete` / `turn_aborted` lifecycle events
final class CodexMonitor {
    private enum RolloutLifecycle: Equatable {
        case unknown
        case running(turnId: String?)
        case waiting(turnId: String?)
        case completed(turnId: String?)
        case aborted(turnId: String?)
    }

    private struct RolloutCacheEntry {
        var offset: UInt64 = 0
        var lastScannedSize: UInt64 = 0
        var lastMtime: Date?
        var lifecycle: RolloutLifecycle = .unknown
        var lastEventDate: Date?
    }

    private let stateDBPath: String
    private var rolloutCache: [String: RolloutCacheEntry] = [:]
    private var observedRunningIds: Set<String> = []
    private var recentTransitionToComplete: [String: (turnId: String?, at: Date)] = [:]
    private var cliUnreadCompletions: [String: (turnId: String?, completedAt: Date)] = [:]

    init(homeDirectory: String = NSHomeDirectory()) {
        self.stateDBPath = "\(homeDirectory)/.codex/state_5.sqlite"
    }

    func poll(now: Date, recencySeconds: TimeInterval?) -> [SessionItem]? {
        guard FileManager.default.fileExists(atPath: stateDBPath) else { return [] }
        guard let reader = SQLiteReader(path: stateDBPath) else { return nil }

        let codexAppAlive = isCodexAppRunning()
        var results: [SessionItem] = []

        let sql = """
        SELECT t.id, t.name, t.title, t.cwd, t.source,
               t.updated_at_ms, t.rollout_path,
               r.first_unread_turn, r.last_published_turn,
               p.name
        FROM threads t
        LEFT JOIN thread_read_receipts r ON t.id = r.thread_id
        LEFT JOIN projects p ON t.project_id = p.id
        WHERE t.archived = 0
          AND t.attached_thread_parent_id IS NULL
          AND t.agent_nickname IS NULL
          AND t.agent_role IS NULL
          AND t.source NOT LIKE '{"subagent%'
          AND t.source != 'exec'
        ORDER BY t.updated_at_ms DESC
        LIMIT 60
        """

        let ok = reader.query(sql) { stmt in
            guard let threadId = SQLiteReader.string(stmt, col: 0), !threadId.isEmpty else { return }
            let threadName = SQLiteReader.string(stmt, col: 1)
            let rawTitle = SQLiteReader.string(stmt, col: 2) ?? ""
            let cwd = SQLiteReader.string(stmt, col: 3) ?? ""
            let source = SQLiteReader.string(stmt, col: 4) ?? ""
            let updatedAtMs = SQLiteReader.int64(stmt, col: 5)
            let rolloutPath = SQLiteReader.string(stmt, col: 6) ?? ""
            let firstUnreadTurn = SQLiteReader.string(stmt, col: 7)
            let lastPublishedTurn = SQLiteReader.string(stmt, col: 8)
            let projectNameFromDB = SQLiteReader.string(stmt, col: 9)

            let updatedAt = Date(timeIntervalSince1970: Double(updatedAtMs) / 1000.0)
            let itemId = "\(WorkbenchKind.codex.rawValue):\(threadId)"
            let hasBlueDot = (firstUnreadTurn != nil && !(firstUnreadTurn!.isEmpty))

            let age = now.timeIntervalSince(updatedAt)
            let shouldScanRollout = age < 6 * 3600
                || observedRunningIds.contains(itemId)
                || hasBlueDot

            var lifecycle: RolloutLifecycle = .unknown
            var latestActivityDate = updatedAt

            if shouldScanRollout, !rolloutPath.isEmpty {
                let entry = inspectRollout(at: rolloutPath)
                lifecycle = entry.lifecycle
                if let eventDate = entry.lastEventDate, eventDate > latestActivityDate {
                    latestActivityDate = eventDate
                } else if let mtime = entry.lastMtime, mtime > latestActivityDate {
                    latestActivityDate = mtime
                }
            }

            let displayTitle = Self.cleanTitle(name: threadName, rawTitle: rawTitle)
            let projectName = Self.resolveProjectName(dbName: projectNameFromDB, cwd: cwd)

            let activityAge = now.timeIntervalSince(latestActivityDate)
            let freshEnoughForLive = (codexAppAlive && activityAge < 4 * 3600) || (activityAge < 180)

            switch lifecycle {
            case .waiting:
                if freshEnoughForLive {
                    observedRunningIds.insert(itemId)
                    cliUnreadCompletions.removeValue(forKey: itemId)
                    results.append(SessionItem(
                        id: itemId,
                        rawSessionId: threadId,
                        workbench: .codex,
                        title: displayTitle,
                        projectName: projectName,
                        status: .waiting,
                        updatedAt: latestActivityDate
                    ))
                    return
                }

            case .running:
                if freshEnoughForLive {
                    observedRunningIds.insert(itemId)
                    recentTransitionToComplete.removeValue(forKey: itemId)
                    cliUnreadCompletions.removeValue(forKey: itemId)
                    results.append(SessionItem(
                        id: itemId,
                        rawSessionId: threadId,
                        workbench: .codex,
                        title: displayTitle,
                        projectName: projectName,
                        status: .running,
                        updatedAt: latestActivityDate
                    ))
                    return
                }

            case .completed(let completedTurnId):
                if observedRunningIds.contains(itemId) {
                    if recentTransitionToComplete[itemId]?.turnId != completedTurnId {
                        recentTransitionToComplete[itemId] = (completedTurnId, now)
                    }
                    // For standalone CLI sessions without Desktop read receipts
                    if source == "cli" && lastPublishedTurn == nil {
                        if cliUnreadCompletions[itemId]?.turnId != completedTurnId {
                            cliUnreadCompletions[itemId] = (completedTurnId, now)
                        }
                    }

                    // Brief WAL sync grace (<= 1.6s): if Desktop hasn't flushed `thread_read_receipts` yet,
                    // hold smoothly in `.running` instead of flashing a false green LED on threads the user is already viewing!
                    if !hasBlueDot, let transition = recentTransitionToComplete[itemId] {
                        let elapsed = now.timeIntervalSince(transition.at)
                        let receiptsCaughtUp = (transition.turnId != nil && lastPublishedTurn == transition.turnId)
                        if !receiptsCaughtUp && elapsed < 1.6 {
                            results.append(SessionItem(
                                id: itemId,
                                rawSessionId: threadId,
                                workbench: .codex,
                                title: displayTitle,
                                projectName: projectName,
                                status: .running,
                                updatedAt: latestActivityDate
                            ))
                            return
                        }
                    }
                }

            case .aborted, .unknown:
                break
            }

            // Completed & Unread (Exact Codex Desktop Blue Dot!)
            var isUnreadDone = hasBlueDot

            // Pure CLI fallback (no Desktop read_receipts row)
            if !isUnreadDone, source == "cli", lastPublishedTurn == nil,
               cliUnreadCompletions[itemId] != nil {
                isUnreadDone = true
            }

            guard isUnreadDone else { return }

            let observedThisLaunch = observedRunningIds.contains(itemId)
            if !observedThisLaunch, let window = recencySeconds,
               now.timeIntervalSince(latestActivityDate) > window {
                return
            }

            results.append(SessionItem(
                id: itemId,
                rawSessionId: threadId,
                workbench: .codex,
                title: displayTitle,
                projectName: projectName,
                status: .ready,
                updatedAt: latestActivityDate
            ))
        }

        // If query failed mid-lock/checkpoint, return `nil` so coordinator preserves last clean snapshot!
        guard ok else { return nil }
        return results
    }

    // MARK: - Low-Memory Streaming Incremental Rollout Scanner

    private func inspectRollout(at path: String) -> RolloutCacheEntry {
        let cached = rolloutCache[path] ?? RolloutCacheEntry()
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let sizeNum = attrs[.size] as? NSNumber else {
            // Preserve last known state on transient filesystem stat error
            return cached
        }

        let currentSize = sizeNum.uint64Value
        let mtime = attrs[.modificationDate] as? Date

        var entry = cached
        // Only short-circuit when file size hasn't grown AND we've already consumed up to `currentSize`
        if entry.lastScannedSize == currentSize && entry.offset == currentSize && entry.offset > 0 {
            entry.lastMtime = mtime
            rolloutCache[path] = entry
            return entry
        }

        if currentSize < entry.offset {
            entry = RolloutCacheEntry()
        }

        guard let handle = FileHandle(forReadingAtPath: path) else {
            return cached
        }
        defer { try? handle.close() }

        do {
            // Fast bounded backward chunk scan on first encounter of large rollout files (> 512 KB).
            // Never allocates > 1 MB at once even for 300 MB+ rollout logs!
            if entry.offset == 0 && currentSize > 512 * 1024 {
                if let fastEntry = scanBackwardInChunks(handle: handle, fileSize: currentSize, mtime: mtime) {
                    rolloutCache[path] = fastEntry
                    return fastEntry
                }
            }

            try handle.seek(toOffset: entry.offset)
            let chunkSize = 256 * 1024
            var leftover = Data()
            var consumedBytes: UInt64 = 0

            while true {
                let chunk = try handle.read(upToCount: chunkSize) ?? Data()
                if chunk.isEmpty { break }

                var buffer = leftover
                buffer.append(chunk)

                if let lastNL = buffer.lastIndex(of: 0x0A) {
                    let completeSlice = buffer[buffer.startIndex...lastNL]
                    let remainderStart = buffer.index(after: lastNL)
                    leftover = Data(buffer[remainderStart..<buffer.endIndex])
                    consumedBytes += UInt64(completeSlice.count)
                    processRolloutLines(completeSlice, into: &entry)
                } else {
                    leftover = buffer
                }
            }

            entry.offset += consumedBytes
            // Only mark lastScannedSize == currentSize when no partial trailing line awaits completion
            entry.lastScannedSize = leftover.isEmpty ? currentSize : entry.offset
            entry.lastMtime = mtime
            rolloutCache[path] = entry
        } catch {
            return cached
        }

        return entry
    }

    /// Scans backwards from EOF in bounded 1 MB chunks (up to 32 MB lookback) to locate the latest lifecycle event
    /// with O(1) memory even on 300 MB rollout files.
    private func scanBackwardInChunks(handle: FileHandle, fileSize: UInt64, mtime: Date?) -> RolloutCacheEntry? {
        let blockSize: UInt64 = 1024 * 1024
        let maxLookback: UInt64 = 32 * 1024 * 1024
        let floorOffset: UInt64 = fileSize > maxLookback ? (fileSize - maxLookback) : 0

        var cursorEnd = fileSize
        var lastCompleteEOF: UInt64?

        while cursorEnd > floorOffset {
            let chunkStart = cursorEnd > blockSize ? max(floorOffset, cursorEnd - blockSize) : floorOffset
            let readLen = Int(cursorEnd - chunkStart)
            do {
                try handle.seek(toOffset: chunkStart)
                guard let data = try handle.read(upToCount: readLen), !data.isEmpty else { break }

                if lastCompleteEOF == nil {
                    if let lastNL = data.lastIndex(of: 0x0A) {
                        lastCompleteEOF = chunkStart + UInt64(lastNL - data.startIndex) + 1
                    } else {
                        lastCompleteEOF = chunkStart
                    }
                }

                var slice = data[...]
                if chunkStart > 0, let firstNL = slice.firstIndex(of: 0x0A) {
                    slice = slice[slice.index(after: firstNL)...]
                }

                var probe = RolloutCacheEntry()
                processRolloutLines(Data(slice), into: &probe)
                if probe.lifecycle != .unknown {
                    let eof = lastCompleteEOF ?? fileSize
                    probe.offset = eof
                    probe.lastScannedSize = (eof == fileSize) ? fileSize : eof
                    probe.lastMtime = mtime
                    return probe
                }

                // Overlap slightly across chunk boundary? Line boundary alignment via firstNL:
                // Move cursorEnd to the byte right after `firstNL` so the skipped partial line is included in the next earlier chunk!
                if chunkStart > floorOffset, let firstNL = data.firstIndex(of: 0x0A) {
                    let nextEnd = chunkStart + UInt64(firstNL - data.startIndex) + 1
                    cursorEnd = nextEnd < cursorEnd ? nextEnd : chunkStart
                } else {
                    cursorEnd = chunkStart
                }
            } catch {
                return nil
            }
        }

        // No lifecycle event within last 32 MB -> assume idle/unknown and anchor offset at EOF cleanly
        let eof = lastCompleteEOF ?? fileSize
        return RolloutCacheEntry(
            offset: eof,
            lastScannedSize: (eof == fileSize) ? fileSize : eof,
            lastMtime: mtime,
            lifecycle: .unknown,
            lastEventDate: mtime
        )
    }

    private static let needleEventMsg = Data("\"event_msg\"".utf8)
    private static let needleTaskStarted = Data("\"task_started\"".utf8)
    private static let needleTaskComplete = Data("\"task_complete\"".utf8)
    private static let needleTurnAborted = Data("\"turn_aborted\"".utf8)
    private static let needleRequestInput = Data("\"request_user_input\"".utf8)
    private static let needleApproval = Data("\"approval_requested\"".utf8)

    private func processRolloutLines(_ data: Data, into entry: inout RolloutCacheEntry) {
        var lineStart = data.startIndex
        while lineStart < data.endIndex {
            let lineEnd = data[lineStart..<data.endIndex].firstIndex(of: 0x0A) ?? data.endIndex
            let line = data[lineStart..<lineEnd]
            lineStart = lineEnd < data.endIndex ? data.index(after: lineEnd) : data.endIndex

            guard !line.isEmpty,
                  line.range(of: Self.needleEventMsg) != nil else {
                continue
            }

            let isRelevant =
                line.range(of: Self.needleTaskStarted) != nil ||
                line.range(of: Self.needleTaskComplete) != nil ||
                line.range(of: Self.needleTurnAborted) != nil ||
                line.range(of: Self.needleRequestInput) != nil ||
                line.range(of: Self.needleApproval) != nil

            guard isRelevant else { continue }

            guard let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  (obj["type"] as? String) == "event_msg",
                  let payload = obj["payload"] as? [String: Any],
                  let payloadType = payload["type"] as? String else {
                continue
            }

            let turnId = payload["turn_id"] as? String
            if let tsStr = obj["timestamp"] as? String,
               let ts = AntigravityMonitor.parseTimestamp(tsStr) {
                entry.lastEventDate = ts
            }

            switch payloadType {
            case "task_started":
                entry.lifecycle = .running(turnId: turnId)
            case "task_complete":
                entry.lifecycle = .completed(turnId: turnId)
            case "turn_aborted":
                entry.lifecycle = .aborted(turnId: turnId)
            case "request_user_input", "approval_requested":
                entry.lifecycle = .waiting(turnId: turnId)
            default:
                break
            }
        }
    }

    // MARK: - Helpers

    private func isCodexAppRunning() -> Bool {
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex").isEmpty {
            return true
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.chat").isEmpty {
            return true
        }
        return false
    }

    private static func cleanTitle(name: String?, rawTitle: String) -> String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            return n
        }
        let lines = rawTitle
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("# Files mentioned by the user") }

        if let first = lines.first {
            var cleaned = first.replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
            if let pathSep = cleaned.range(of: ": /") {
                cleaned = String(cleaned[..<pathSep.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            if !cleaned.isEmpty {
                return String(cleaned.prefix(80))
            }
        }
        return "Codex Session"
    }

    private static func resolveProjectName(dbName: String?, cwd: String) -> String? {
        if let n = dbName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            return n
        }
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != NSHomeDirectory(), trimmed != "/" else {
            return nil
        }
        let last = URL(fileURLWithPath: trimmed).lastPathComponent
        return last.isEmpty ? nil : last
    }
}
