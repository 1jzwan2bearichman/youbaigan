import Foundation
import SwiftUI
import UserNotifications

#if os(iOS)
    import WidgetKit
#endif

@MainActor
extension Store {
    func snapshotDay() {
        guard archive, budget.ready else { return }
        let row = DayReport(budget, Date(), spending, keep: keepDetails)
        var all = history.filter { $0.id != row.id }
        all.append(row)
        history = all.sorted { $0.day < $1.day }
        if !applyingRemote {
            setHistoryUpdatedAt(Date(), for: row.id)
        }
    }

    static var journalURL: URL {
        URL.applicationSupportDirectory.appending(path: "Youbaigan/journal.json")
    }
    func saveJournal() {
        do {
            try FileManager.default.createDirectory(
                at: Self.journalURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(history).write(to: Self.journalURL, options: .atomic)
        } catch { status = "保存日历失败 · \(error.localizedDescription)" }
    }
    func changed() {
        snapshotDay()
        notify()
        #if os(iOS)
            WidgetCenter.shared.reloadAllTimelines()
            LiveSession.refresh(engine(at: Date()))
            WatchLink.shared.send(budget, spending)
        #endif
    }
    func setNotifications(_ enabled: Bool) {
        Task {
            do {
                if enabled {
                    let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [
                        .alert, .sound,
                    ])
                    guard granted else {
                        status = "请在系统设置中允许通知"
                        return
                    }
                }
                alerts = enabled
                notify()
            } catch { status = error.localizedDescription }
        }
    }
    func notify() {
        let previous = pending
        previous?.cancel()
        let center = UNUserNotificationCenter.current()
        let ids = (0..<14).map { "payoff.\($0)" }
        pending = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: ids)
            guard budget.ready, alerts else { return }
            for (i, id) in ids.enumerated() {
                guard !Task.isCancelled else { return }
                let day = Calendar.current.date(byAdding: .day, value: i, to: Date())!
                guard let time = engine(at: day).target, time > Date() else { continue }
                let message = UNMutableNotificationContent()
                message.title = "今天回本了！"
                message.body = "按当前预算估算，今天的生活费已经赚够了。"
                message.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, time.timeIntervalSinceNow), repeats: false)
                do {
                    try await center.add(
                        UNNotificationRequest(identifier: id, content: message, trigger: trigger))
                } catch { status = "通知安排失败" }
            }
        }
    }
    func celebrate(_ covered: Bool) {
        if !covered {
            victory = false
            return
        }
        victory = true
        #if os(iOS)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        flash?.cancel()
        flash = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { victory = false }
        }
    }
}

// MARK: - CloudKit Sync Integration

@MainActor
extension Store {
    private static let settingsUpdatedKey = "sync.settingsUpdatedAt"
    private static let ledgerUpdatedKey = "sync.ledgerUpdatedAt"
    private static let historyUpdatedKey = "sync.historyUpdatedAt"
    private static let deletedPrefix = "sync.deleted."

    var settingsUpdatedAt: Date {
        get { (UserDefaults.standard.object(forKey: Self.settingsUpdatedKey) as? Date) ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: Self.settingsUpdatedKey) }
    }

    var ledgerUpdatedAt: Date {
        get { (UserDefaults.standard.object(forKey: Self.ledgerUpdatedKey) as? Date) ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: Self.ledgerUpdatedKey) }
    }

    var historyTimestamps: [String: Date] {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.historyUpdatedKey),
                  let dict = try? JSONDecoder().decode([String: Date].self, from: data)
            else { return [:] }
            return dict
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.historyUpdatedKey)
            }
        }
    }

    func markSettingsUpdated(_ date: Date = Date()) {
        settingsUpdatedAt = date
    }

    func markLedgerUpdated(_ date: Date = Date()) {
        ledgerUpdatedAt = date
    }

    func setHistoryUpdatedAt(_ date: Date, for dayKey: String) {
        var map = historyTimestamps
        map[dayKey] = date
        historyTimestamps = map
    }

    func deletedPurchaseIDs(for dayKey: String) -> Set<UUID> {
        let raw = UserDefaults.standard.stringArray(forKey: Self.deletedPrefix + dayKey) ?? []
        return Set(raw.compactMap(UUID.init(uuidString:)))
    }

    func setDeletedPurchaseIDs(_ ids: Set<UUID>, for dayKey: String) {
        let key = Self.deletedPrefix + dayKey
        if ids.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(ids.map { $0.uuidString }, forKey: key)
        }
    }

    func recordDeletedPurchaseID(_ id: UUID, dayKey: String) {
        var ids = deletedPurchaseIDs(for: dayKey)
        ids.insert(id)
        setDeletedPurchaseIDs(ids, for: dayKey)
    }

    func pruneOldDeletedIDs(keeping todayKey: String) {
        let keepKey = Self.deletedPrefix + todayKey
        for key in UserDefaults.standard.dictionaryRepresentation().keys
        where key.hasPrefix(Self.deletedPrefix) && key != keepKey {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    func syncWithCloud(force: Bool = false) {
        guard cloudSync else { return }
        let now = Date()
        if !force, now.timeIntervalSince(lastCloudSync) < 10 { return }
        lastCloudSync = now

        syncTask?.cancel()
        syncTask = Task { @MainActor [weak self] in
            guard let self, self.cloudSync else { return }
            let syncDate = Date()
            let todayKey = BudgetConfig.key(syncDate)
            let localSettings = SyncedSettings(
                budget: self.budget,
                archive: self.archive,
                keepDetails: self.keepDetails,
                updatedAt: self.settingsUpdatedAt
            )
            let localEntries = self.spending.entries(at: syncDate)
            let localDeleted = self.deletedPurchaseIDs(for: todayKey)
            let localLedgerTime = self.ledgerUpdatedAt
            let localHistory = self.history
            let localHistoryTimes = self.historyTimestamps

            let result = await self.cloudCoordinator.reconcile(
                localSettings: localSettings,
                todayKey: todayKey,
                localEntries: localEntries,
                localDeleted: localDeleted,
                localLedgerUpdatedAt: localLedgerTime,
                localHistory: localHistory,
                localHistoryTimestamps: localHistoryTimes
            )
            guard !Task.isCancelled, let result, self.cloudSync else { return }
            self.applyCloudResult(result, dayKey: todayKey, at: syncDate)
        }
    }

    func scheduleCloudPush() {
        guard cloudSync, !applyingRemote else { return }
        pushTask?.cancel()
        pushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, let self, self.cloudSync else { return }
            let now = Date()
            let todayKey = BudgetConfig.key(now)
            let settings: SyncedSettings? = self.budget.ready
                ? SyncedSettings(
                    budget: self.budget,
                    archive: self.archive,
                    keepDetails: self.keepDetails,
                    updatedAt: self.settingsUpdatedAt
                )
                : nil
            let entries = self.spending.entries(at: now)
            let deleted = self.deletedPurchaseIDs(for: todayKey)
            let ledger: SyncedLedger? = (!entries.isEmpty || !deleted.isEmpty)
                ? SyncedLedger(
                    dayKey: todayKey,
                    purchases: entries,
                    deletedIDs: Array(deleted),
                    updatedAt: self.ledgerUpdatedAt
                )
                : nil
            let times = self.historyTimestamps
            let historyItems = self.history.map { report in
                SyncedDayHistory(report: report, updatedAt: times[report.id] ?? report.day)
            }
            await self.cloudCoordinator.pushOnly(
                settings: settings,
                ledger: ledger,
                history: historyItems
            )
        }
    }

    private func applyCloudResult(
        _ result: CloudSyncReconcileResult,
        dayKey: String,
        at date: Date
    ) {
        applyingRemote = true
        defer { applyingRemote = false }

        var anyLocalChange = false

        if result.settings.localChanged {
            budget = result.settings.merged.budget
            budget.save()
            archive = result.settings.merged.archive
            keepDetails = result.settings.merged.keepDetails
            settingsUpdatedAt = result.settings.merged.updatedAt
            anyLocalChange = true
        }

        if result.ledger.localChanged {
            var updated = spending
            updated.replaceEntries(result.ledger.entries, at: date)
            spending = updated
            spending.save()
            setDeletedPurchaseIDs(result.ledger.deletedIDs, for: dayKey)
            ledgerUpdatedAt = result.ledger.updatedAt
            anyLocalChange = true
        }

        if result.history.localChanged {
            history = result.history.merged
            historyTimestamps = result.history.timestamps
            anyLocalChange = true
        } else if result.history.timestamps != historyTimestamps {
            historyTimestamps = result.history.timestamps
        }

        if anyLocalChange {
            changed()
        }
    }
}

struct NotificationSettings: View {
    @ObservedObject var store: Store

    var body: some View {
        Toggle("回本通知", isOn: Binding(get: { store.alerts }, set: { store.setNotifications($0) }))
        Toggle("iCloud 同步", isOn: $store.cloudSync)
        if !store.status.isEmpty { Text(store.status).font(.caption).foregroundStyle(gold) }
        Text("同步设置、今日记录与盈亏日历（占用你的 iCloud 空间）；空间满或未登录时仅使用本机数据。")
            .font(.caption).foregroundStyle(.secondary)
    }
}
