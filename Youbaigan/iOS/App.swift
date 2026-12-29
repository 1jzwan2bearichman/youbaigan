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
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let c = store.budget
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let e = store.engine(at: tick.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 20) {
                        Text("又白干嘞").font(.title.bold())
                        Spacer()
                        Button {
                            journal = true
                        } label: {
                            Image(systemName: "calendar")
                        }.accessibilityLabel("盈亏日历")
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
                            Image(systemName: e.workingDay ? "flame.fill" : "moon.stars.fill").foregroundStyle(
                                gold)
                            Text(e.workingDay || e.income > 0 ? (c.hidden ? "回本进度" : "今日净额") : "今日已用").bold()
                            Spacer()
                            Text(e.stage.rawValue).foregroundStyle(.secondary)
                        }.font(.subheadline)
                        Text(e.workingDay || e.income > 0 ? (c.hidden ? e.percent : e.netText) : money(e.burned, c.hidden))
                            .font(.system(size: 54, weight: .heavy, design: .rounded)).lineLimit(1)
                            .minimumScaleFactor(0.4).foregroundStyle(e.workingDay ? e.netColor : .white)
                        if e.workingDay {
                            if !c.hidden { Score(e: e) }
                            Divider()
                            if store.victory {
                                Victory()
                            } else {
                                HStack {
                                    Text(e.payoff).bold()
                                    Spacer()
                                    if !c.hidden && e.daily > 0 {
                                        Text(
                                            e.covered
                                                ? "为自己 " + labor(e.ownSeconds) : "还差 " + money(e.remaining, false)
                                        )
                                        .font(.caption).foregroundStyle(e.covered ? jade : gold)
                                    }
                                }.lineLimit(1).minimumScaleFactor(0.75)
                            }
                            if e.daily > 0 { Bar(fraction: e.progress, green: true).frame(height: 5) }
                            if e.stage == .after && !c.hidden {
                                LabeledContent("预计结余", value: money(e.surplus, false)).font(.subheadline)
                            }
                        }
                    }.padding(22).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26))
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
                    Breakdown(e: e).padding(16).background(
                        .white.opacity(0.055), in: RoundedRectangle(cornerRadius: 20))
                    LiveButton(e: e)
                    Button {
                        snapshot = tick.date
                        sharing = true
                    } label: {
                        Label(e.stage == .after ? "生成下班战报" : "生成分享图", systemImage: "square.and.arrow.up").bold()
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).controlSize(.large).tint(.white)
                    Text(notice).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }.monospacedDigit().padding(22).frame(maxWidth: 600)
            }.onChange(of: e.covered) { _, value in
                store.celebrate(value)
                LiveSession.refresh(e)
            }
        }
        .background(
            RadialGradient(
                colors: [ember.opacity(0.19), .clear], center: .topLeading, startRadius: 0, endRadius: 450
            ).background(ink).ignoresSafeArea()
        )
        .onChange(of: phase) { _, newPhase in if newPhase == .active { store.expire(); store.syncWithCloud() } }
        .sheet(isPresented: $recording) { SpendingSheet(store: store) { recording = false } }
        .sheet(isPresented: $journal) { Journal(store: store) }
        .sheet(isPresented: $editing) { Setup(store: store) { editing = false } }
        .sheet(isPresented: $sharing) { ShareView(e: store.engine(at: snapshot)) }
    }
}
