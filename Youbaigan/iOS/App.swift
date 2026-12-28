import SwiftUI

@main struct PhoneApp: App {
    static let shared = Store()
    @StateObject private var store = PhoneApp.shared
    var body: some Scene {
        WindowGroup {
            Group {
                if store.budget.ready { Today(store: store) } else { Setup(store: store) {} }
            }.preferredColorScheme(.dark).tint(gold)
        }
    }
}

struct Today: View {
    @ObservedObject var store: Store
    @LocalState private var recording = false
    @LocalState private var journal = false
    @LocalState private var editing = false
    @LocalState private var sharing = false
    @LocalState private var snapshot = Date()
    @LocalState private var loss = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let c = store.budget
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let e = store.engine(at: tick.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(spacing: 20) {
                        Text("又白干嘞").font(.title.bold())
                        Spacer()
                        Button {
                            journal = true
                        } label: {
                            Image(systemName: "calendar")
                        }.accessibilityLabel("打工日历")
                        Button {
                            store.toggle()
                        } label: {
                            Image(systemName: c.hidden ? "eye.slash" : "eye")
                        }.accessibilityLabel("切换隐私模式")
                        Button {
                            editing = true
                        } label: {
                            Image(systemName: "gearshape")
                        }.accessibilityLabel("预算设置")
                    }.foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            if e.covered {
                                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(jade)
                            } else if !e.workingDay {
                                Image(systemName: "moon.stars.fill").foregroundStyle(gold)
                            } else {
                                Flame(rate: e.rate, live: phase == .active, loss: loss).frame(
                                    width: 29, height: 36)
                            }
                            Text(speed(e.rate, c.hidden)).foregroundStyle(gold).bold()
                            Spacer()
                            Text(e.stage.rawValue).foregroundStyle(.secondary)
                        }
                        Text(e.summary)
                            .font(.system(size: 52, weight: .heavy, design: .rounded)).lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .foregroundStyle(e.netColor)
                        if e.workingDay {
                            Score(e: e)
                            Race(e: e, thickness: 6)
                            Divider()
                            if store.victory { Victory() } else { Text(e.payoff).font(.title2.bold()) }
                            if e.covered || e.stage == .after {
                                Text(
                                    (e.stage == .after ? "预计结余 " : "扣除全天成本后 ") + money(e.surplus, c.hidden)
                                        + " · 为自己 " + labor(e.ownSeconds)
                                ).font(.caption).foregroundStyle(e.surplus < 0 ? ember : jade)
                            }
                        } else {
                            Text("今天休息，工资暂停计时").font(.headline)
                        }
                        Text("全天成本 " + money(e.daily, c.hidden)).font(.caption).foregroundStyle(.secondary)
                        Text(e.detail).foregroundStyle(.secondary)
                        if e.workingDay && e.daily > 0 { Bar(fraction: e.progress, green: true).frame(height: 3) }
                    }.padding(22).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
                    Button {
                        recording = true
                    } label: {
                        Label("记一笔", systemImage: "plus")
                            .font(.headline.bold())
                            .foregroundStyle(ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(ember, in: Capsule())
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !e.line.isEmpty { Text(e.line).font(.headline).foregroundStyle(gold) }
                    LiveButton(e: e)
                    if e.workingDay { WorkPanel(e: e) }
                    Text("今日已烧").bold()
                    Costs(e: e)
                    Button {
                        snapshot = tick.date
                        sharing = true
                    } label: {
                        Label(e.stage == .after ? "生成下班战报" : "生成分享图", systemImage: "square.and.arrow.up").bold()
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).controlSize(.large).tint(.white)
                    Text(notice).font(.caption2).foregroundStyle(.secondary)
                }.monospacedDigit().padding(22).frame(maxWidth: 600)
            }.onChange(of: e.covered) { _, value in store.celebrate(value) }.onChange(of: e.net, initial: true) {
                _, _ in loss = e.flameLoss(after: loss)
            }
        }
        .background(
            RadialGradient(
                colors: [ember.opacity(0.19), .clear], center: .topLeading, startRadius: 0, endRadius: 450
            ).background(ink).ignoresSafeArea()
        )
        .onChange(of: phase) { _, newPhase in if newPhase == .active { store.expire() } }
        .sheet(isPresented: $recording) { SpendingSheet(store: store) { recording = false } }
        .sheet(isPresented: $journal) { Journal(store: store) }
        .sheet(isPresented: $editing) { Setup(store: store) { editing = false } }
        .sheet(isPresented: $sharing) { ShareView(e: store.engine(at: snapshot)) }
    }
}
