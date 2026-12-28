import SwiftUI
import WatchConnectivity

final class WatchStatus: NSObject, ObservableObject, WCSessionDelegate {
    @Published var data = [String: Any]()
    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?
    ) {
        self.session(session, didReceiveApplicationContext: session.receivedApplicationContext)
    }
    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        DispatchQueue.main.async { self.data = context }
    }
}
@main struct PayoffWatch: App {
    @StateObject var status = WatchStatus()
    var body: some Scene {
        WindowGroup {
            TimelineView(.everyMinute) { tick in
                VStack(spacing: 10) {
                    Label("又白干嘞", systemImage: "flame.fill").foregroundStyle(.orange)
                    if let date = status.data["date"] as? Date,
                        Calendar.current.isDate(date, inSameDayAs: tick.date),
                        let target = status.data["target"] as? Date
                    {
                        if target != Date.distantPast && target <= tick.date {
                            Text("今天已回本").foregroundStyle(.mint)
                        } else {
                            Text(status.data["label"] as? String ?? "").bold()
                            if target > tick.date { Text(timerInterval: min(date, target)...target).monospacedDigit() }
                        }
                        Text("同步于 " + date.formatted(date: .omitted, time: .shortened)).font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("打开 iPhone 端更新今日进度").font(.caption)
                    }
                }
            }
        }
    }
}
