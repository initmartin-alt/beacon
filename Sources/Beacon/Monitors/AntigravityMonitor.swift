import Foundation

/// Monitors local Antigravity (Desktop / IDE / CLI) sessions via read-only inspection of:
///   - ~/.gemini/<variant>/conversation_summaries.db
///   - ~/.gemini/<variant>/annotations/<conversation_id>.pbtxt  (exact `last_user_view_time` blue-dot parity)
///
/// Preserves per-root snapshots on transient DB lock/checkpoint races and caches last known
/// `last_user_view_time` timestamps so partial `.pbtxt` rewrites never flash false unread dots.
final class AntigravityMonitor {
    private struct VariantRoot {
        let kind: WorkbenchKind
        let directory: String
    }

    private let roots: [VariantRoot]
    private var previouslyRunningIds: Set<String> = []
    private var lastItemsByRoot: [WorkbenchKind: [SessionItem]] = [:]
    private var cachedViewTimes: [String: Date] = [:]

    init(homeDirectory: String = NSHomeDirectory()) {
        self.roots = [
            VariantRoot(kind: .antigravity, directory: "\(homeDirectory)/.gemini/antigravity"),
            VariantRoot(kind: .antigravityIDE, directory: "\(homeDirectory)/.gemini/antigravity-ide"),
            VariantRoot(kind: .antigravityCLI, directory: "\(homeDirectory)/.gemini/antigravity-cli")
        ]
    }

    func poll(now: Date, recencySeconds: TimeInterval?) -> [SessionItem]? {
        var combined: [SessionItem] = []
        var currentlyRunningIds: Set<String> = []

        for root in roots {
            let dbPath = "\(root.directory)/conversation_summaries.db"
            guard FileManager.default.fileExists(atPath: dbPath) else {
                lastItemsByRoot[root.kind] = []
                continue
            }

            guard let reader = SQLiteReader(path: dbPath) else {
                // Transiently busy/unopenable: preserve ONLY this root's last known items!
                combined.append(contentsOf: lastItemsByRoot[root.kind] ?? [])
                continue
            }

            let sql = """
            SELECT conversation_id, title, status, not_fully_idle, killed,
                   last_modified_time, workspace_uris
            FROM conversation_summaries
            WHERE nesting_depth = 0
              AND killed = 0
              AND parent_conversation_id = ''
              AND agent_name = ''
            ORDER BY last_modified_time DESC
            LIMIT 60
            """

            var rootResults: [SessionItem] = []
            let ok = reader.query(sql) { stmt in
                guard let cid = SQLiteReader.string(stmt, col: 0), !cid.isEmpty else { return }
                let rawTitle = SQLiteReader.string(stmt, col: 1) ?? ""
                let statusStr = SQLiteReader.string(stmt, col: 2) ?? ""
                let notFullyIdle = SQLiteReader.int64(stmt, col: 3)
                let lastModStr = SQLiteReader.string(stmt, col: 5) ?? ""
                let workspaceURIs = SQLiteReader.string(stmt, col: 6) ?? ""

                guard let lastModified = Self.parseTimestamp(lastModStr) else { return }

                let itemId = "\(root.kind.rawValue):\(cid)"
                let upperStatus = statusStr.uppercased()

                let isWaiting = upperStatus.contains("WAITING")
                let isRunningRaw = upperStatus.contains("RUNNING") || notFullyIdle != 0
                // Guard against ancient orphaned rows stuck in RUNNING after a hard crash (>12h stale)
                let isRunning = isRunningRaw && now.timeIntervalSince(lastModified) < 12 * 3600

                let annotationPath = "\(root.directory)/annotations/\(cid).pbtxt"
                let freshAnnotation = Self.readAnnotation(at: annotationPath)
                if let vt = freshAnnotation?.lastUserViewTime {
                    // Always keep monotonically newest known view time
                    if let prev = cachedViewTimes[itemId] {
                        cachedViewTimes[itemId] = max(prev, vt)
                    } else {
                        cachedViewTimes[itemId] = vt
                    }
                }
                let effectiveViewTime = cachedViewTimes[itemId] ?? freshAnnotation?.lastUserViewTime

                let resolvedTitle = Self.cleanTitle(primary: rawTitle, fallback: freshAnnotation?.title)
                let projectName = Self.extractProjectName(fromWorkspaceURIs: workspaceURIs)

                if isWaiting {
                    currentlyRunningIds.insert(itemId)
                    rootResults.append(SessionItem(
                        id: itemId,
                        rawSessionId: cid,
                        workbench: root.kind,
                        title: resolvedTitle,
                        projectName: projectName,
                        status: .waiting,
                        updatedAt: lastModified
                    ))
                    return
                }

                if isRunning {
                    currentlyRunningIds.insert(itemId)
                    rootResults.append(SessionItem(
                        id: itemId,
                        rawSessionId: cid,
                        workbench: root.kind,
                        title: resolvedTitle,
                        projectName: projectName,
                        status: .running,
                        updatedAt: lastModified
                    ))
                    return
                }

                // Idle / Completed: mirror Antigravity's exact blue unread dot logic!
                // Use tighter 1.0s threshold for sessions we actively observed running, and 2.5s
                // margin for background idle rows so brief DB-vs-annotation flush skew never flashes green.
                let observedThisLaunch = previouslyRunningIds.contains(itemId)
                let skewTolerance: TimeInterval = observedThisLaunch ? 1.0 : 2.5

                let hasBlueDot: Bool
                if let lastViewed = effectiveViewTime {
                    hasBlueDot = lastModified.timeIntervalSince(lastViewed) > skewTolerance
                } else {
                    // Only treat missing annotation file as unread if the file genuinely doesn't exist yet
                    hasBlueDot = !FileManager.default.fileExists(atPath: annotationPath)
                }

                guard hasBlueDot else { return }

                if !observedThisLaunch, let window = recencySeconds,
                   now.timeIntervalSince(lastModified) > window {
                    return
                }

                rootResults.append(SessionItem(
                    id: itemId,
                    rawSessionId: cid,
                    workbench: root.kind,
                    title: resolvedTitle,
                    projectName: projectName,
                    status: .ready,
                    updatedAt: lastModified
                ))
            }

            if ok {
                lastItemsByRoot[root.kind] = rootResults
                combined.append(contentsOf: rootResults)
            } else {
                // Query aborted mid-checkpoint/lock -> preserve this root's last clean snapshot!
                combined.append(contentsOf: lastItemsByRoot[root.kind] ?? [])
            }
        }

        previouslyRunningIds.formUnion(currentlyRunningIds)
        return combined
    }

    // MARK: - Annotation Parser

    private struct AnnotationInfo {
        let title: String?
        let lastUserViewTime: Date?
    }

    private static func readAnnotation(at path: String) -> AnnotationInfo? {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8), !content.isEmpty else {
            return nil
        }

        var viewTime: Date?
        // Format: last_user_view_time:{seconds:1796181602  nanos:858000000}
        if let blockRange = content.range(of: "last_user_view_time:") {
            let tail = content[blockRange.upperBound...]
            if let openBrace = tail.firstIndex(of: "{"),
               let closeBrace = tail[openBrace...].firstIndex(of: "}") {
                let inner = String(tail[tail.index(after: openBrace)..<closeBrace])
                let sec = extractInt(after: "seconds:", in: inner)
                let nanos = extractInt(after: "nanos:", in: inner) ?? 0
                if let sec {
                    viewTime = Date(timeIntervalSince1970: Double(sec) + Double(nanos) / 1_000_000_000.0)
                }
            }
        }

        return AnnotationInfo(title: nil, lastUserViewTime: viewTime)
    }

    private static func extractInt(after key: String, in text: String) -> Int64? {
        guard let range = text.range(of: key) else { return nil }
        let rest = text[range.upperBound...].drop(while: { $0 == " " || $0 == "\t" })
        let digits = rest.prefix(while: { $0.isNumber })
        return Int64(digits)
    }

    // MARK: - Helpers

    private static func cleanTitle(primary: String, fallback: String?) -> String {
        let trimmed = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let fb = fallback?.trimmingCharacters(in: .whitespacesAndNewlines), !fb.isEmpty {
            return fb
        }
        return "Untitled Session"
    }

    private static func extractProjectName(fromWorkspaceURIs raw: String) -> String? {
        guard let data = raw.data(using: .utf8),
              let uris = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = uris.first,
              let url = URL(string: first) else {
            return nil
        }
        let name = url.lastPathComponent
        guard !name.isEmpty, name != "/" else { return nil }
        return name
    }

    /// Parses Antigravity timestamps like `2026-12-02 04:15:18.51359+00:00` or `2026-12-02T04:15:18Z`.
    static func parseTimestamp(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 19 else { return nil }

        let normalized = s.replacingOccurrences(of: " ", with: "T")

        if let d = isoWithFractional.date(from: normalized) { return d }
        if let d = isoPlain.date(from: normalized) { return d }

        guard let dotIdx = normalized.firstIndex(of: ".") else { return nil }
        let afterDot = normalized[normalized.index(after: dotIdx)...]
        let fracDigits = afterDot.prefix(while: { $0.isNumber })
        let tzPart = afterDot.dropFirst(fracDigits.count)
        let paddedFrac = String(fracDigits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        let rebuilt = String(normalized[..<dotIdx]) + "." + paddedFrac + String(tzPart)
        return isoWithFractional.date(from: rebuilt)
    }

    private static let isoWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
