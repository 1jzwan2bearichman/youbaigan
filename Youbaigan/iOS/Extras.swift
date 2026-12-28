import ActivityKit
import AppIntents
import SwiftUI
import WatchConnectivity

@MainActor enum LiveSession {
    static func content(_ e: BurnEngine) -> ActivityContent<PayoffAttributes.ContentState>? {
        guard let target = e.target, !e.covered else { return nil }
        return ActivityContent(
            state: .init(target: target, label: "预计 " + hm(target) + " 回本"), staleDate: target)
    }
    static func refresh(_ e: BurnEngine, stop: Bool = false) {
        for activity in Activity<PayoffAttributes>.activities {
            Task {
                if !stop, let update = content(e) {
                    await activity.update(update)
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }
}

struct LiveButton: View {
    let e: BurnEngine
    @LocalState var active = !Activity<PayoffAttributes>.activities.isEmpty
    @LocalState var message = ""
    var body: some View {
        Group {
            if active || (e.target != nil && !e.covered) {
                Button {
                    active = !Activity<PayoffAttributes>.activities.isEmpty
                    if active {
                        LiveSession.refresh(e, stop: true)
                        active = false
                    } else if let content = LiveSession.content(e) {
                        do {
                            _ = try Activity.request(
                                attributes: PayoffAttributes(), content: content, pushType: nil)
                            active = true
                            message = ""
                        } catch { message = "无法开启，请检查系统实时活动设置。" }
                    }
                } label: {
                    Label(active ? "结束实时活动" : "锁屏与灵动岛倒计时", systemImage: "timer")
                }
                if !message.isEmpty { Text(message).font(.caption) }
            }
        }
        .onChange(of: e.covered) { _, covered in
            if covered { active = false }
        }
    }
}

struct AddPurchase: AppIntent {
    static var title: LocalizedStringResource = "记一笔消费"
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "金额（元）") var amount: String
    @Parameter(title: "备注") var note: String?
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = PhoneApp.shared
        guard store.budget.ready, let cents = TodaySpending.cents(amount) else {
            return .result(dialog: "请先设置预算，并输入有效金额。")
        }
        store.record(cents, note: note ?? "")
        return .result(dialog: "已记入今日手记。")
    }
}
struct QueryPayoff: AppIntent {
    static var title: LocalizedStringResource = "查询今日回本时间"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = PhoneApp.shared
        let line = store.budget.ready ? store.engine(at: Date()).payoff : "请先设置预算"
        return .result(dialog: "\(line)")
    }
}
struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddPurchase(), phrases: ["用\(.applicationName)记一笔"], shortTitle: "记一笔",
            systemImageName: "plus.circle")
        AppShortcut(
            intent: QueryPayoff(), phrases: ["\(.applicationName)几点回本"], shortTitle: "几点回本",
            systemImageName: "clock")
    }
}

final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    weak var store: Store?
    func start(_ store: Store) {
        guard WCSession.isSupported() else { return }
        self.store = store
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    @MainActor func send(_ c: BudgetConfig, _ book: TodaySpending) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
            WCSession.default.isWatchAppInstalled
        else { return }
        let e = BurnEngine(c, at: Date(), spending: book)
        // The watch gets only the projected time, never salary, amounts or notes.
        try? WCSession.default.updateApplicationContext([
            "date": Date(), "label": c.ready ? e.payoff : "请先设置预算",
            "target": e.target ?? Date.distantPast,
        ])
    }
    func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?
    ) { resend() }
    func sessionWatchStateDidChange(_ session: WCSession) { resend() }
    func resend() {
        Task { @MainActor in
            if let store { send(store.budget, store.spending) }
        }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
