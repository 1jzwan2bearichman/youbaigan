import CloudKit
import Foundation

final class CloudKitTransport: CloudSyncTransport, @unchecked Sendable {
    static let containerIdentifier = "iCloud.cn.hookedstudio.youbaigan"
    static let zoneID = CKRecordZone.ID(
        zoneName: "YoubaiganSync",
        ownerName: CKCurrentUserDefaultName
    )

    private enum RecordType {
        static let settings = "SyncSettings"
        static let ledger = "TodayLedger"
        static let history = "DayHistory"
    }

    static let settingsRecordName = "settings"

    static func ledgerRecordName(dayKey: String) -> String {
        "ledger.\(dayKey)"
    }

    static func historyRecordName(dayKey: String) -> String {
        "day.\(dayKey)"
    }

    private enum Field {
        static let payload = "payload"
        static let updatedAt = "updatedAt"
        static let dayKey = "dayKey"
    }

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var container: CKContainer {
        CKContainer(identifier: Self.containerIdentifier)
    }

    private var database: CKDatabase {
        container.privateCloudDatabase
    }

    func isAccountAvailable() async -> Bool {
        do {
            let status = try await container.accountStatus()
            return status == .available
        } catch {
            return false
        }
    }

    func fetchAll(todayKey: String) async throws -> CloudSyncSnapshot {
        var snapshot = CloudSyncSnapshot()
        var token: CKServerChangeToken? = nil
        var moreComing = true

        while moreComing {
            do {
                let page = try await database.recordZoneChanges(
                    inZoneWith: Self.zoneID,
                    since: token
                )
                for (_, result) in page.modificationResultsByID {
                    guard case .success(let mod) = result else { continue }
                    applyRecord(mod.record, todayKey: todayKey, into: &snapshot)
                }
                token = page.changeToken
                moreComing = page.moreComing
            } catch {
                let failure = Self.classify(error)
                if failure.kind == .zoneNotFound {
                    return CloudSyncSnapshot()
                }
                throw failure
            }
        }

        return snapshot
    }

    func push(
        settings: SyncedSettings?,
        ledger: SyncedLedger?,
        history: [SyncedDayHistory]
    ) async throws {
        var records: [CKRecord] = []

        if let settings, let data = try? encoder.encode(settings) {
            let recordID = CKRecord.ID(recordName: Self.settingsRecordName, zoneID: Self.zoneID)
            let record = CKRecord(recordType: RecordType.settings, recordID: recordID)
            record[Field.payload] = data as CKRecordValue
            record[Field.updatedAt] = settings.updatedAt as CKRecordValue
            records.append(record)
        }

        if let ledger, let data = try? encoder.encode(ledger) {
            let recordID = CKRecord.ID(recordName: Self.ledgerRecordName(dayKey: ledger.dayKey), zoneID: Self.zoneID)
            let record = CKRecord(recordType: RecordType.ledger, recordID: recordID)
            record[Field.dayKey] = ledger.dayKey as CKRecordValue
            record[Field.payload] = data as CKRecordValue
            record[Field.updatedAt] = ledger.updatedAt as CKRecordValue
            records.append(record)
        }

        for item in history {
            guard let data = try? encoder.encode(item.report) else { continue }
            let recordID = CKRecord.ID(recordName: Self.historyRecordName(dayKey: item.report.id), zoneID: Self.zoneID)
            let record = CKRecord(recordType: RecordType.history, recordID: recordID)
            record[Field.dayKey] = item.report.id as CKRecordValue
            record[Field.payload] = data as CKRecordValue
            record[Field.updatedAt] = item.updatedAt as CKRecordValue
            records.append(record)
        }

        guard !records.isEmpty else { return }

        try await ensureZone()

        // CloudKit recommends <= 400 records per modifyRecords request.
        let batchSize = 300
        var index = 0
        while index < records.count {
            let end = min(index + batchSize, records.count)
            let batch = Array(records[index..<end])
            do {
                let outcome = try await database.modifyRecords(
                    saving: batch,
                    deleting: [],
                    savePolicy: .allKeys,
                    atomically: false
                )
                for (_, result) in outcome.saveResults {
                    if case .failure(let err) = result {
                        let failure = Self.classify(err)
                        if failure.kind == .quotaExceeded {
                            throw failure
                        }
                    }
                }
            } catch {
                throw Self.classify(error)
            }
            index = end
        }
    }

    private func ensureZone() async throws {
        let zone = CKRecordZone(zoneID: Self.zoneID)
        do {
            _ = try await database.save(zone)
        } catch {
            let failure = Self.classify(error)
            if failure.kind == .conflict { return }
            throw failure
        }
    }

    private func applyRecord(
        _ record: CKRecord,
        todayKey: String,
        into snapshot: inout CloudSyncSnapshot
    ) {
        guard let data = record[Field.payload] as? Data else { return }
        switch record.recordType {
        case RecordType.settings:
            if let decoded = try? decoder.decode(SyncedSettings.self, from: data) {
                snapshot.settings = decoded
            }
        case RecordType.ledger:
            if let decoded = try? decoder.decode(SyncedLedger.self, from: data),
               decoded.dayKey == todayKey
            {
                snapshot.ledger = decoded
            }
        case RecordType.history:
            if let report = try? decoder.decode(DayReport.self, from: data) {
                let updatedAt =
                    (record[Field.updatedAt] as? Date)
                    ?? record.modificationDate
                    ?? report.day
                snapshot.history[report.id] = SyncedDayHistory(
                    report: report,
                    updatedAt: updatedAt
                )
            }
        default:
            break
        }
    }

    static func classify(_ error: Error) -> CloudSyncFailure {
        if let failure = error as? CloudSyncFailure { return failure }
        guard let ckError = error as? CKError else {
            return CloudSyncFailure(.other)
        }

        if ckError.code == .partialFailure,
           let partial = ckError.partialErrorsByItemID?.values
        {
            var firstMapped: CloudSyncFailure?
            for inner in partial {
                let mapped = classify(inner)
                if mapped.kind == .quotaExceeded { return mapped }
                if firstMapped == nil { firstMapped = mapped }
            }
            if let firstMapped { return firstMapped }
        }

        switch ckError.code {
        case .quotaExceeded:
            return CloudSyncFailure(.quotaExceeded, retryAfter: ckError.retryAfterSeconds)
        case .notAuthenticated,
             .permissionFailure,
             .accountTemporarilyUnavailable,
             .managedAccountRestricted,
             .missingEntitlement,
             .badContainer:
            return CloudSyncFailure(.unauthenticated)
        case .networkUnavailable,
             .networkFailure,
             .serviceUnavailable,
             .requestRateLimited,
             .zoneBusy:
            return CloudSyncFailure(.network, retryAfter: ckError.retryAfterSeconds)
        case .serverRecordChanged:
            return CloudSyncFailure(.conflict)
        case .zoneNotFound, .userDeletedZone:
            return CloudSyncFailure(.zoneNotFound)
        default:
            return CloudSyncFailure(.other)
        }
    }
}
