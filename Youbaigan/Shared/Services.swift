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

struct NotificationSettings: View {
    @ObservedObject var store: Store

    var body: some View {
        Toggle("回本通知", isOn: Binding(get: { store.alerts }, set: { store.setNotifications($0) }))
        if !store.status.isEmpty { Text(store.status).font(.caption).foregroundStyle(gold) }
        Text("通知设置立即生效。").font(.caption).foregroundStyle(.secondary)
    }
}
