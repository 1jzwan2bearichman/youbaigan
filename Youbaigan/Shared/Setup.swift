import SwiftUI

#if os(iOS)
    import WidgetKit
#endif

@MainActor final class Store: ObservableObject {
    @Published var budget = BudgetConfig.load()
    @Published var spending = TodaySpending.load()
    private var dayObserver: NSObjectProtocol?

    @Published var history =
        (try? JSONDecoder().decode([DayReport].self, from: Data(contentsOf: Store.journalURL))) ?? []
    { didSet { saveJournal() } }
    @Published var archive = UserDefaults.standard.bool(forKey: "archive") {
        didSet {
            UserDefaults.standard.set(archive, forKey: "archive")
            snapshotDay()
        }
    }
    @Published var keepDetails = UserDefaults.standard.bool(forKey: "details") {
        didSet {
            UserDefaults.standard.set(keepDetails, forKey: "details")
            snapshotDay()
        }
    }
    @Published var alerts = UserDefaults.standard.bool(forKey: "alerts") {
        didSet { UserDefaults.standard.set(alerts, forKey: "alerts") }
    }
    @Published var sync = UserDefaults.standard.bool(forKey: "sync") {
        didSet { UserDefaults.standard.set(sync, forKey: "sync") }
    }
    @Published var status = ""
    @Published var victory = false
    var flash: Task<Void, Never>?
    var pending: Task<Void, Never>?
    var cloudObserver: NSObjectProtocol?
    init() {
        #if os(iOS)
            WatchLink.shared.start(self)
        #endif
        if sync { connect() }
        expire()
        dayObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.expire() }
        }
    }

    deinit {
        if let cloudObserver { NotificationCenter.default.removeObserver(cloudObserver) }
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
    }

    func expire() {
        var updated = spending
        if updated.expire(at: Date()) {
            spending = updated
            spending.save()
        }
        if sync { pull() } else { changed() }
    }

    func record(_ cents: Int, note: String) {
        var updated = spending
        updated.add(cents: cents, note: note, at: Date())
        save(updated)
    }

    func delete(_ id: UUID) {
        var updated = spending
        updated.remove(id)
        save(updated)
    }

    private func save(_ updated: TodaySpending) {
        pushChanges(from: spending, to: updated)
        spending = updated
        spending.save()
        changed()
    }

    func engine(at date: Date) -> BurnEngine {
        BurnEngine(budget, at: date, spending: spending)
    }

    func commit(_ value: BudgetConfig) {
        guard value.valid else { return }
        budget = value
        budget.ready = true
        budget.save()
        pushPlan()
        changed()
    }
    func toggle() {
        var updated = budget
        updated.hidden.toggle()
        budget = updated
        budget.save()
        changed()
    }
}

struct AmountField: View {
    var label: String
    @Binding var value: Double
    @LocalState private var raw = ""
    var body: some View {
        TextField(label, text: $raw)
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
            .multilineTextAlignment(.trailing).monospacedDigit()
            .onAppear {
                if value > 0 && raw.isEmpty {
                    raw = value.formatted(.number.grouping(.never).precision(.fractionLength(0...6)))
                }
            }
            .onChange(of: raw) { _, text in
                let cleaned = text.replacingOccurrences(of: ",", with: ".")
                value = cleaned.isEmpty ? 0 : Double(cleaned) ?? -1
            }
    }
}
struct Setup: View {
    @ObservedObject var store: Store
    var done: () -> Void
    @LocalState private var c: BudgetConfig
    @LocalState private var step = 0
    @LocalState private var sharing = false
    @LocalState private var unlocked = false
    init(store: Store, done: @escaping () -> Void) {
        self.store = store
        self.done = done
        _c = State(initialValue: store.budget)
    }
    func clock(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    from: DateComponents(hour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60))!
            },
            set: { time in
                minutes.wrappedValue =
                    Calendar.current.component(.hour, from: time) * 60
                    + Calendar.current.component(.minute, from: time)
            })
    }
    var body: some View {
        if store.budget.hidden && !unlocked {
            VStack(spacing: 18) {
                Image(systemName: "eye.slash").font(.largeTitle)
                Text("预算设置包含薪资和支出金额")
                Button("临时查看设置") { unlocked = true }
                Button("取消", action: done)
            }.padding()
        } else {
            editor
        }
    }
    @ViewBuilder var editor: some View {
        let e = BurnEngine(c, at: Date(), spending: store.spending)
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("又白干嘞   /   0\(step+1)   —   03").font(.caption.bold()).foregroundStyle(gold)
                Spacer()
                if store.budget.ready { Button("取消", action: done) }
            }
            if c.ready {
                Picker("设置", selection: $step) {
                    Text("工时").tag(0)
                    Text("开支").tag(1)
                    Text("偏好").tag(2)
                }.pickerStyle(.segmented)
            } else {
                Text(["你的一秒值多少？", "每月固定开支", "生存报告"][step]).font(.largeTitle.bold())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CalculationHelp()
                    if step == 0 {
                        HStack {
                            Text("税后月薪 ¥")
                            AmountField(label: "月薪", value: $c.salary)
                        }
                        HStack {
                            Text("每月计薪天数")
                            AmountField(label: "天数", value: $c.days)
                        }
                        DatePicker("上班", selection: clock($c.start), displayedComponents: .hourAndMinute)
                        DatePicker("下班", selection: clock($c.end), displayedComponents: .hourAndMinute)
                        Toggle("扣除午休", isOn: $c.lunchEnabled)
                        if c.lunchEnabled {
                            DatePicker(
                                "午休开始", selection: clock($c.lunchStart), displayedComponents: .hourAndMinute)
                            DatePicker("午休结束", selection: clock($c.lunchEnd), displayedComponents: .hourAndMinute)
                        }
                        ShiftOptions(c: $c)
                        Text("计薪天数 1–31 天。下班须晚于上班。午休只扣除与班次重叠的时间。").font(.caption).foregroundStyle(.secondary)
                        if !c.validSchedule {
                            Text("请检查起止时间，扣除午休后须有有效工时。").font(.caption).foregroundStyle(ember)
                        }
                    } else if step == 1 {
                        Text("只填每月固定开支。用 ↑ 调整时间轴顺序，手记消费不用重复填。").font(.caption).foregroundStyle(.secondary)
                        ForEach($c.items) { $item in
                            HStack {
                                Button {
                                    if let i = c.items.firstIndex(where: { $0.id == item.id }), i > 0 {
                                        c.items.swapAt(i, i - 1)
                                    }
                                } label: {
                                    Image(systemName: "arrow.up")
                                }.buttonStyle(.plain)
                                    .disabled(item.id == c.items.first?.id).accessibilityLabel("上移分类")
                                TextField("分类", text: $item.name)
                                Text("¥").foregroundStyle(.secondary)
                                AmountField(label: "0", value: $item.amount)
                                Button {
                                    c.items.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "minus.circle").foregroundStyle(ember)
                                }.buttonStyle(.plain).accessibilityLabel("删除分类")
                            }
                        }
                        Button("＋ 添加分类") { c.items.append(Expense(name: "")) }
                        Text(c.valid ? "每月合计   " + money(c.cost, false) : "请填写分类名和非负预算，总额不超过十亿元。").bold()
                    } else if c.ready {
                        Connections(store: store)
                        #if os(iOS)
                            Picker("组件主题", selection: Binding(get: { c.theme ?? "夜色" }, set: { c.theme = $0 })) {
                                ForEach(["夜色", "松林", "晚霞"], id: \.self) { Text($0) }
                            }
                        #else
                            MacOptions()
                        #endif
                        if c.valid { Text("每月为固定开支打工 " + String(format: "%.2f 天", e.survivalDays)) }
                    } else {
                        Text("每月为生活成本打工").foregroundStyle(.secondary)
                        Text(String(format: "%.2f 天", e.survivalDays)).font(
                            .system(size: 48, weight: .heavy, design: .rounded)
                        ).foregroundStyle(ember)
                        if e.survivalDays > c.days { Text("整月工资也盖不住预算。") }
                        if let top = c.items.max(by: { $0.amount < $1.amount }), top.amount > 0 {
                            Text("打工最久的一笔是「\(top.name)」，占预算 \(Int((e.share(top)*100).rounded()))%。")
                        }
                        Divider()
                        Text("每天固定烧掉 " + money(e.fixedDaily, c.hidden))
                        Text(speed(e.rate, c.hidden) + "   ·   " + e.payoff).foregroundStyle(gold)
                        Button("生成首张分享图") { sharing = true }
                    }
                    Text(notice).font(.caption2).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                }.padding(.vertical, 6)
            }
            HStack {
                if !c.ready && step > 0 { Button("上一步") { step -= 1 } }
                Spacer()
                Button(c.ready || step == 2 ? (c.ready ? "保存设置" : "开始烧吧") : "下一步") {
                    if c.ready || step == 2 {
                        store.commit(c)
                        done()
                    } else {
                        step += 1
                    }
                }.buttonStyle(.borderedProminent).tint(ember).controlSize(.large)
                    .disabled(!c.ready && step == 0 ? !c.validPay : !c.valid)
            }
        }.padding(24).background(ink).preferredColorScheme(.dark)
            .onChange(of: store.budget.salary) { _, _ in if store.sync { c = store.budget } }
            .onChange(of: store.sync) { _, enabled in
                if enabled { c = store.budget }
            }
            .sheet(isPresented: $sharing) { ShareView(e: e) }
    }
}

private struct CalculationHelp: View {
    var body: some View {
        DisclosureGroup("怎么算的？") {
            VStack(alignment: .leading, spacing: 10) {
                Text("房租等固定开支按当月天数平分，每天 24 小时匀速烧，睡觉也算。")
                Text("吃饭、打车用「＋记一笔」，确认后一次算入今天。已经算进固定开支的就别再记了。")
                Text("月薪除以计薪天数就是日薪。只在有效工时里赚钱，扣掉午休，下班就停。")
                Text("当前净额 = 已赚 − 已烧。已烧包括到现在的固定开支和今天的手记。")
                Text("赚够全天固定开支加今天的手记才算回本。再记一笔，回本时间可能推迟。")
            }.font(.callout).foregroundStyle(.secondary).padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct SpendingSheet: View {
    @ObservedObject var store: Store
    let done: () -> Void
    @LocalState private var amount = ""
    @LocalState private var note = ""
    @LocalState private var undo: UUID?
    @FocusState private var focused: Bool
    func submit() {
        let parts = amount.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard let cents = TodaySpending.cents(parts.first.map(String.init) ?? "") else { return }
        store.record(cents, note: parts.count > 1 ? String(parts[1]) : note)
        undo = store.spending.entries(at: Date()).last?.id
        amount = ""
        note = ""
        focused = false
    }

    var body: some View {
        let hidden = store.budget.hidden
        let cents = TodaySpending.cents(
            amount.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? "")
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("记一笔 · 消费试算").font(.title2.bold())
                Spacer()
                Button("完成", action: done)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("仅确认后计入。固定开支不用重复记。")
                        .font(.caption).foregroundStyle(.secondary)
                    if !hidden {
                        HStack {
                            ForEach(["咖啡", "午饭", "打车"], id: \.self) { name in
                                Button(name) {
                                    note = name
                                    amount = ["咖啡": "18", "午饭": "25", "打车": "30"][name]!
                                    focused = true
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    Group {
                        if hidden {
                            SecureField("金额（元）", text: $amount)
                        } else {
                            TextField("金额（元）", text: $amount)
                        }
                    }
                    .focused($focused)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #else
                        .onSubmit { submit() }
                        .onAppear { focused = true }
                    #endif
                    if hidden { SecureField("备注（选填）", text: $note) } else { TextField("备注（选填）", text: $note) }
                    if !amount.isEmpty && cents == nil {
                        Text("金额须大于 0，不超过 10 亿元，最多两位小数。").font(.caption).foregroundStyle(ember)
                    }
                    if let cents, !hidden {
                        let now = Date()
                        let old = store.engine(at: now)
                        let preview = previewEngine(cents, now)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("又白干了 " + labor(Double(cents) / 100 / old.wage)).font(.title3.bold())
                            Text(old.workingDay ? old.payoff + " → " + preview.payoff : "按工作日时薪折算，今天休息")
                                .font(.caption)
                            if old.covered && !preview.covered && store.budget.voice == "毒舌" { Text("自由体验卡要到期了。") }
                        }.foregroundStyle(gold)
                    }
                    Button(action: submit) {
                        Text("确认记入").bold().frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(cents == nil)
                    if let undo, store.spending.entries(at: Date()).contains(where: { $0.id == undo }) {
                        Button("已记入 · 撤销") {
                            store.delete(undo)
                            self.undo = nil
                        }
                    }
                    TimelineView(.everyMinute) { tick in
                        let entries = store.spending.entries(at: tick.date)
                        let e = store.engine(at: tick.date)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("今天共 \(entries.count) 笔")
                                Spacer()
                                Text(money(store.spending.total(at: tick.date), hidden)).monospacedDigit()
                            }.font(.headline)
                            HStack {
                                Text("全天成本 " + money(e.daily, hidden))
                                Spacer()
                                Text(e.payoff)
                            }.font(.caption).foregroundStyle(gold)
                            Group {
                                LazyVStack(spacing: 14) {
                                    ForEach(entries.reversed()) { item in
                                        HStack {
                                            Text(hidden ? "••••" : (item.note.isEmpty ? "未备注" : item.note))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(money(Double(item.cents) / 100, hidden)).monospacedDigit()
                                            Button(role: .destructive) {
                                                store.delete(item.id)
                                            } label: {
                                                Image(systemName: "trash").padding(5)
                                            }.buttonStyle(.plain).accessibilityLabel("删除这笔消费")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }.padding(22).textFieldStyle(.roundedBorder).background(ink)
            .preferredColorScheme(.dark).tint(ember)
    }
    func previewEngine(_ cents: Int, _ now: Date) -> BurnEngine {
        var copy = store.spending
        copy.add(cents: cents, note: "", at: now)
        return BurnEngine(store.budget, at: now, spending: copy)
    }
}
