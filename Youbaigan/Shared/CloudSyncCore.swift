import Foundation

enum CloudSyncErrorKind: Equatable, Sendable {
    case quotaExceeded
    case unauthenticated
    case network
    case conflict
    case zoneNotFound
    case other
}

struct CloudSyncFailure: Error, Equatable, Sendable {
    let kind: CloudSyncErrorKind
    let retryAfter: TimeInterval?

    init(_ kind: CloudSyncErrorKind, retryAfter: TimeInterval? = nil) {
        self.kind = kind
        self.retryAfter = retryAfter
    }
}

struct SyncedSettings: Codable, Equatable, Sendable {
    var budget: BudgetConfig
    var archive: Bool
    var keepDetails: Bool
    var updatedAt: Date
}

struct SyncedLedger: Codable, Equatable, Sendable {
    var dayKey: String
    var purchases: [TodaySpending.Purchase]
    var deletedIDs: [UUID]
    var updatedAt: Date
}

struct SyncedDayHistory: Codable, Equatable, Sendable {
    var report: DayReport
    var updatedAt: Date
}

struct CloudSyncSnapshot: Equatable, Sendable {
    var settings: SyncedSettings?
    var ledger: SyncedLedger?
    var history: [String: SyncedDayHistory]

    init(
        settings: SyncedSettings? = nil,
        ledger: SyncedLedger? = nil,
        history: [String: SyncedDayHistory] = [:]
    ) {
        self.settings = settings
        self.ledger = ledger
        self.history = history
    }
}

struct SettingsMergeResult: Equatable, Sendable {
    let merged: SyncedSettings
    let shouldPush: Bool
    let localChanged: Bool
}

struct LedgerMergeResult: Equatable, Sendable {
    let entries: [TodaySpending.Purchase]
    let deletedIDs: Set<UUID>
    let updatedAt: Date
    let shouldPush: Bool
    let localChanged: Bool
}

struct HistoryMergeResult: Equatable, Sendable {
    let merged: [DayReport]
    let timestamps: [String: Date]
    let toPush: [SyncedDayHistory]
    let localChanged: Bool
}

enum CloudSyncMerger {
    static func mergeSettings(
        local: SyncedSettings,
        remote: SyncedSettings?
    ) -> SettingsMergeResult {
        let localHidden = local.budget.hidden
        guard var remote, remote.budget.valid, remote.budget.ready else {
            let canPush = local.budget.valid && local.budget.ready
            return SettingsMergeResult(merged: local, shouldPush: canPush, localChanged: false)
        }

        if !local.budget.ready {
            remote.budget.hidden = localHidden
            return SettingsMergeResult(merged: remote, shouldPush: false, localChanged: true)
        }

        if remote.updatedAt > local.updatedAt {
            remote.budget.hidden = localHidden
            var normalizedLocal = local
            normalizedLocal.budget.hidden = localHidden
            let changed =
                normalizedLocal.budget != remote.budget
                || normalizedLocal.archive != remote.archive
                || normalizedLocal.keepDetails != remote.keepDetails
            return SettingsMergeResult(merged: remote, shouldPush: false, localChanged: changed)
        }

        if local.updatedAt > remote.updatedAt {
            return SettingsMergeResult(
                merged: local,
                shouldPush: local.budget.valid && local.budget.ready,
                localChanged: false
            )
        }

        return SettingsMergeResult(merged: local, shouldPush: false, localChanged: false)
    }

    static func mergeLedger(
        dayKey: String,
        localEntries: [TodaySpending.Purchase],
        localDeleted: Set<UUID>,
        localUpdatedAt: Date,
        remote: SyncedLedger?
    ) -> LedgerMergeResult {
        guard let remote, remote.dayKey == dayKey else {
            let hasLocalData = !localEntries.isEmpty || !localDeleted.isEmpty
            return LedgerMergeResult(
                entries: localEntries,
                deletedIDs: localDeleted,
                updatedAt: localUpdatedAt,
                shouldPush: hasLocalData,
                localChanged: false
            )
        }

        let mergedDeleted = localDeleted.union(remote.deletedIDs)
        var seen = Set<UUID>()
        var mergedEntries: [TodaySpending.Purchase] = []

        for item in localEntries where !mergedDeleted.contains(item.id) {
            if seen.insert(item.id).inserted {
                mergedEntries.append(item)
            }
        }
        for item in remote.purchases where !mergedDeleted.contains(item.id) {
            if seen.insert(item.id).inserted {
                mergedEntries.append(item)
            }
        }

        let remoteAlive = remote.purchases.filter { !mergedDeleted.contains($0.id) }
        let localChanged = (mergedEntries != localEntries) || (mergedDeleted != localDeleted)
        let shouldPush =
            (mergedEntries != remoteAlive)
            || (mergedDeleted != Set(remote.deletedIDs))
        let mergedUpdatedAt = max(localUpdatedAt, remote.updatedAt)

        return LedgerMergeResult(
            entries: mergedEntries,
            deletedIDs: mergedDeleted,
            updatedAt: mergedUpdatedAt,
            shouldPush: shouldPush,
            localChanged: localChanged
        )
    }

    static func mergeHistory(
        local: [DayReport],
        localTimestamps: [String: Date],
        remote: [String: SyncedDayHistory]
    ) -> HistoryMergeResult {
        var localByID: [String: DayReport] = [:]
        for item in local {
            localByID[item.id] = item
        }

        let allIDs = Set(localByID.keys).union(remote.keys)
        var mergedReports: [DayReport] = []
        var mergedTimestamps = localTimestamps
        var toPush: [SyncedDayHistory] = []
        var localChanged = false

        for id in allIDs {
            let lReport = localByID[id]
            let rItem = remote[id]

            switch (lReport, rItem) {
            case (let l?, nil):
                let ts = localTimestamps[id] ?? l.day
                mergedReports.append(l)
                mergedTimestamps[id] = ts
                toPush.append(SyncedDayHistory(report: l, updatedAt: ts))

            case (nil, let r?):
                mergedReports.append(r.report)
                mergedTimestamps[id] = r.updatedAt
                localChanged = true

            case (let l?, let r?):
                let lTs = localTimestamps[id] ?? l.day
                if r.updatedAt > lTs {
                    mergedReports.append(r.report)
                    mergedTimestamps[id] = r.updatedAt
                    if r.report != l { localChanged = true }
                } else if lTs > r.updatedAt {
                    mergedReports.append(l)
                    mergedTimestamps[id] = lTs
                    if r.report != l {
                        toPush.append(SyncedDayHistory(report: l, updatedAt: lTs))
                    }
                } else {
                    let lScore = richnessScore(l)
                    let rScore = richnessScore(r.report)
                    if rScore > lScore {
                        mergedReports.append(r.report)
                        mergedTimestamps[id] = r.updatedAt
                        localChanged = true
                    } else if lScore > rScore {
                        mergedReports.append(l)
                        mergedTimestamps[id] = lTs
                        toPush.append(SyncedDayHistory(report: l, updatedAt: lTs))
                    } else {
                        mergedReports.append(l)
                        mergedTimestamps[id] = lTs
                    }
                }

            case (nil, nil):
                break
            }
        }

        mergedReports.sort { $0.day < $1.day }
        return HistoryMergeResult(
            merged: mergedReports,
            timestamps: mergedTimestamps,
            toPush: toPush,
            localChanged: localChanged
        )
    }

    private static func richnessScore(_ report: DayReport) -> Int {
        var score = 0
        if let details = report.details { score += 10 + details.count }
        if report.timeline != nil { score += 5 }
        return score
    }
}

protocol CloudSyncTransport: Sendable {
    func isAccountAvailable() async -> Bool
    func fetchAll(todayKey: String) async throws -> CloudSyncSnapshot
    func push(
        settings: SyncedSettings?,
        ledger: SyncedLedger?,
        history: [SyncedDayHistory]
    ) async throws
}

struct CloudSyncReconcileResult: Equatable, Sendable {
    let settings: SettingsMergeResult
    let ledger: LedgerMergeResult
    let history: HistoryMergeResult
}

actor CloudSyncCoordinator {
    static let defaultQuotaCooldown: TimeInterval = 1800

    private let transport: CloudSyncTransport
    private let quotaCooldown: TimeInterval
    private let now: @Sendable () -> Date
    private var quotaCooldownUntil: Date?

    init(
        transport: CloudSyncTransport,
        quotaCooldown: TimeInterval = CloudSyncCoordinator.defaultQuotaCooldown,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.transport = transport
        self.quotaCooldown = quotaCooldown
        self.now = now
    }

    var isInQuotaCooldown: Bool {
        guard let until = quotaCooldownUntil else { return false }
        return now() < until
    }

    func resetCooldown() {
        quotaCooldownUntil = nil
    }

    func reconcile(
        localSettings: SyncedSettings,
        todayKey: String,
        localEntries: [TodaySpending.Purchase],
        localDeleted: Set<UUID>,
        localLedgerUpdatedAt: Date,
        localHistory: [DayReport],
        localHistoryTimestamps: [String: Date]
    ) async -> CloudSyncReconcileResult? {
        guard await transport.isAccountAvailable() else { return nil }

        let snapshot: CloudSyncSnapshot
        do {
            snapshot = try await transport.fetchAll(todayKey: todayKey)
        } catch {
            recordFailure(error)
            return nil
        }

        let settingsRes = CloudSyncMerger.mergeSettings(
            local: localSettings,
            remote: snapshot.settings
        )
        let ledgerRes = CloudSyncMerger.mergeLedger(
            dayKey: todayKey,
            localEntries: localEntries,
            localDeleted: localDeleted,
            localUpdatedAt: localLedgerUpdatedAt,
            remote: snapshot.ledger
        )
        let historyRes = CloudSyncMerger.mergeHistory(
            local: localHistory,
            localTimestamps: localHistoryTimestamps,
            remote: snapshot.history
        )

        var pushSettings: SyncedSettings?
        if settingsRes.shouldPush {
            var sanitized = settingsRes.merged
            sanitized.budget.hidden = false
            pushSettings = sanitized
        }

        let pushLedger: SyncedLedger? = ledgerRes.shouldPush
            ? SyncedLedger(
                dayKey: todayKey,
                purchases: ledgerRes.entries,
                deletedIDs: Array(ledgerRes.deletedIDs),
                updatedAt: ledgerRes.updatedAt
            )
            : nil

        let pushHistory = historyRes.toPush

        if (pushSettings != nil || pushLedger != nil || !pushHistory.isEmpty) && !isInQuotaCooldown {
            do {
                try await transport.push(
                    settings: pushSettings,
                    ledger: pushLedger,
                    history: pushHistory
                )
            } catch {
                recordFailure(error)
            }
        }

        return CloudSyncReconcileResult(
            settings: settingsRes,
            ledger: ledgerRes,
            history: historyRes
        )
    }

    func pushOnly(
        settings: SyncedSettings?,
        ledger: SyncedLedger?,
        history: [SyncedDayHistory]
    ) async {
        guard settings != nil || ledger != nil || !history.isEmpty else { return }
        guard !isInQuotaCooldown else { return }
        guard await transport.isAccountAvailable() else { return }

        var sanitizedSettings = settings
        if var s = sanitizedSettings {
            guard s.budget.valid, s.budget.ready else {
                sanitizedSettings = nil
                if ledger == nil && history.isEmpty { return }
                return await performSilentPush(settings: nil, ledger: ledger, history: history)
            }
            s.budget.hidden = false
            sanitizedSettings = s
        }

        await performSilentPush(settings: sanitizedSettings, ledger: ledger, history: history)
    }

    private func performSilentPush(
        settings: SyncedSettings?,
        ledger: SyncedLedger?,
        history: [SyncedDayHistory]
    ) async {
        do {
            try await transport.push(settings: settings, ledger: ledger, history: history)
        } catch {
            recordFailure(error)
        }
    }

    private func recordFailure(_ error: Error) {
        if let failure = error as? CloudSyncFailure, failure.kind == .quotaExceeded {
            let duration = max(quotaCooldown, failure.retryAfter ?? 0)
            quotaCooldownUntil = now().addingTimeInterval(duration)
        }
    }
}
