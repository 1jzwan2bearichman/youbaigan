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
        pending?.cancel()
        let center = UNUserNotificationCenter.current()
        let ids = (0..<14).map { "payoff.\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard budget.ready, alerts else { return }
        pending = Task {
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

struct Connections: View {
    @ObservedObject var store: Store
    @LocalState private var ask = false
    var body: some View {
        Toggle("回本通知", isOn: Binding(get: { store.alerts }, set: { store.setNotifications($0) }))
        Toggle(
            "iCloud 同步",
            isOn: Binding(get: { store.sync }, set: { if $0 { ask = true } else { store.sync = false } })
        )
        .confirmationDialog(
            "同步预算和今日手记（含备注），已有云端预算优先。本机历史与隐私开关不会上传。", isPresented: $ask, titleVisibility: .visible
        ) {
            Button("开启同步") { store.connect() }
        }
        if !store.status.isEmpty { Text(store.status).font(.caption).foregroundStyle(gold) }
        Text("通知与同步立即生效。关闭同步会停止交换数据，云端预算仍保留。").font(.caption).foregroundStyle(.secondary)
    }
}

extension Store {
    func connect() {
        guard FileManager.default.ubiquityIdentityToken != nil else {
            sync = false
            status = "请确认已登录 iCloud，并使用已配置 iCloud 权限的签名版本。"
            return
        }
        let cloud = NSUbiquitousKeyValueStore.default
        guard cloud.synchronize() else {
            status = "暂时无法连接 iCloud"
            sync = false
            return
        }
        sync = true
        status = ""
        if cloudObserver == nil {
            cloudObserver = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
                queue: .main
            ) { [weak self] n in
                let reason = n.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                Task { @MainActor in
                    if reason == NSUbiquitousKeyValueStoreAccountChange
                        || reason == NSUbiquitousKeyValueStoreQuotaViolationChange
                    {
                        self?.sync = false
                        self?.status = "iCloud 账户变更或空间不足，同步已暂停"
                    } else {
                        self?.pull()
                    }
                }
            }
        }
        pull()
        if cloud.data(forKey: "plan") == nil { pushPlan() }
        pushChanges(from: TodaySpending(), to: spending)
    }
    func pushPlan() {
        guard sync, budget.ready else { return }
        var value = budget
        value.hidden = false
        if let data = try? JSONEncoder().encode(value) {
            NSUbiquitousKeyValueStore.default.set(data, forKey: "plan")
        }
    }
    func pushChanges(from old: TodaySpending, to new: TodaySpending) {
        guard sync else { return }
        let now = Date()
        let key = "entry." + BudgetConfig.key(now) + "."
        let before = old.entries(at: now)
        let after = new.entries(at: now)
        let cloud = NSUbiquitousKeyValueStore.default
        for item in before where !after.contains(where: { $0.id == item.id }) {
            cloud.set("deleted", forKey: key + item.id.uuidString)
        }
        for item in after where !before.contains(where: { $0.id == item.id }) {
            if let data = try? JSONEncoder().encode(item) {
                cloud.set(data, forKey: key + item.id.uuidString)
            }
        }
    }
    func pull() {
        guard sync else { return }
        let cloud = NSUbiquitousKeyValueStore.default
        if let data = cloud.data(forKey: "plan"),
            var plan = try? JSONDecoder().decode(BudgetConfig.self, from: data), plan.valid && plan.ready
        {
            plan.hidden = budget.hidden
            budget = plan
            budget.save()
        }
        let now = Date()
        let prefix = "entry." + BudgetConfig.key(now) + "."
        var book = spending
        for (key, value) in cloud.dictionaryRepresentation where key.hasPrefix("entry.") {
            if key < prefix {
                cloud.removeObject(forKey: key)
                continue
            }
            guard key.hasPrefix(prefix), let id = UUID(uuidString: String(key.dropFirst(prefix.count)))
            else { continue }
            if value as? String == "deleted" {
                book.remove(id)
            } else if let data = value as? Data,
                let p = try? JSONDecoder().decode(TodaySpending.Purchase.self, from: data), p.id == id,
                !book.entries(at: now).contains(where: { $0.id == id })
            {
                book.add(cents: p.cents, note: p.note, at: now, id: id)
            }
        }
        spending = book
        spending.save()
        changed()
    }
}
