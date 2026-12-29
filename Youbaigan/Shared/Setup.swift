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
            guard !applyingRemote else { return }
            markSettingsUpdated()
            snapshotDay()
            scheduleCloudPush()
        }
    }
    @Published var keepDetails = UserDefaults.standard.bool(forKey: "details") {
        didSet {
            UserDefaults.standard.set(keepDetails, forKey: "details")
            guard !applyingRemote else { return }
            markSettingsUpdated()
            snapshotDay()
            scheduleCloudPush()
        }
    }
    @Published var alerts = UserDefaults.standard.bool(forKey: "alerts") {
        didSet { UserDefaults.standard.set(alerts, forKey: "alerts") }
    }
    @Published var cloudSync =
        (UserDefaults.standard.object(forKey: "cloudSync") as? Bool) ?? true
    {
        didSet {
            UserDefaults.standard.set(cloudSync, forKey: "cloudSync")
            if cloudSync {
                syncWithCloud(force: true)
            } else {
                syncTask?.cancel()
                pushTask?.cancel()
            }
        }
    }
    @Published var status = ""
    @Published var victory = false
    var flash: Task<Void, Never>?
    var pending: Task<Void, Never>?
    var syncTask: Task<Void, Never>?
    var pushTask: Task<Void, Never>?
    var lastCloudSync = Date.distantPast
    var applyingRemote = false
    lazy var cloudCoordinator = CloudSyncCoordinator(transport: CloudKitTransport())

    init() {
        #if os(iOS)
            WatchLink.shared.start(self)
        #endif
        expire()
        dayObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.expire()
                self?.syncWithCloud()
            }
        }
        if cloudSync {
            syncWithCloud(force: true)
        }
    }

    deinit {
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        syncTask?.cancel()
        pushTask?.cancel()
    }

    func expire() {
        var updated = spending
        if updated.expire(at: Date()) {
            spending = updated
            spending.save()
            pruneOldDeletedIDs(keeping: BudgetConfig.key(Date()))
        }
        changed()
    }

    /// 最近一次本机「记一笔」，供 Mac 胶囊弹出文案。远端同步写入不会更新它。
    @Published var lastLocalRecord: LocalRecord?
    struct LocalRecord: Equatable {
        var id = UUID()
        var cents: Int
        var income: Bool
        /// 支出折算的工时（秒）；收入或无法计算时为 nil。
        var wastedSeconds: Double?
    }

    func record(_ cents: Int, note: String, income: Bool = false) {
        let wage = engine(at: Date()).wage
        var updated = spending
        updated.add(cents: cents, note: note, income: income, at: Date())
        markLedgerUpdated()
        save(updated)
        scheduleCloudPush()
        let wasted = (!income && wage > 0) ? Double(cents) / 100 / wage : nil
        lastLocalRecord = LocalRecord(cents: cents, income: income, wastedSeconds: wasted)
    }

    func delete(_ id: UUID) {
        var updated = spending
        updated.remove(id)
        recordDeletedPurchaseID(id, dayKey: BudgetConfig.key(Date()))
        markLedgerUpdated()
        save(updated)
        scheduleCloudPush()
    }

    private func save(_ updated: TodaySpending) {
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
        markSettingsUpdated()
        changed()
        scheduleCloudPush()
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
                if c.ready {
                    Text("预算设置").font(.title2.bold())
                } else {
                    Text("第 \(step+1) 步，共 3 步").font(.caption.bold()).foregroundStyle(gold)
                }
                Spacer()
                if store.budget.ready { Button("取消", action: done) }
            }
            if c.ready {
                Picker("设置", selection: $step) {
                    Text("工时").tag(0)
                    Text("开支").tag(1)
                    Text("偏好").tag(2)
                }.pickerStyle(.segmented).labelsHidden()
            } else {
                Text(["月薪与工时", "每月固定开支", "预算预览"][step]).font(.largeTitle.bold())
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                        if !(1...31).contains(c.days) {
                            Text("计薪天数应为 1–31 天").font(.caption).foregroundStyle(ember)
                        }
                        if !c.validSchedule {
                            Text("请检查起止时间，扣除午休后须有有效工时。").font(.caption).foregroundStyle(ember)
                        }
                    } else if step == 1 {
                        Text("日常记账的支出不用重复填。").font(.caption).foregroundStyle(.secondary)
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
                        Picker("文案", selection: Binding(get: { c.voice ?? "毒舌" }, set: { c.voice = $0 })) {
                            ForEach(["毒舌", "温柔", "极简"], id: \.self) { Text($0) }
                        }
                        NotificationSettings(store: store)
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
                    if step == 0 || step == 2 { CalculationHelp() }
                }.padding(.vertical, 6)
            }
            HStack {
                if !c.ready && step > 0 { Button("上一步") { step -= 1 } }
                Spacer()
                Button {
                    if c.ready || step == 2 {
                        store.commit(c)
                        done()
                    } else {
                        step += 1
                    }
                } label: {
                    Text(c.ready ? "保存设置" : step == 2 ? "开始烧吧" : "下一步")
                        .font(.headline).foregroundStyle(ink)
                        .frame(minWidth: 120, minHeight: 42).background(ember, in: Capsule())
                }.buttonStyle(.plain)
                    .opacity((!c.ready && step == 0 ? c.validPay : c.valid) ? 1 : 0.45)
                    .disabled(!c.ready && step == 0 ? !c.validPay : !c.valid)
            }
        }.padding(24).background(ink).preferredColorScheme(.dark)
            .sheet(isPresented: $sharing) { ShareView(e: e) }
    }
}

private struct CalculationHelp: View {
    var body: some View {
        DisclosureGroup("怎么算的？") {
            VStack(alignment: .leading, spacing: 10) {
                Text("日薪 = 税后月薪 ÷ 计薪天数，午休不计薪。")
                Text("净额 = 已赚 − 当前消耗。固定开支按时间平摊，手记即时计入。")
                Text("工资和手记收入覆盖全天固定开支及手记支出就回本。")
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
    @LocalState private var income = false
    @FocusState private var focused: Bool
    @FocusState private var editingNote: Bool
    func submit() {
        let parts = amount.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard let cents = TodaySpending.cents(parts.first.map(String.init) ?? "") else { return }
        store.record(cents, note: parts.count > 1 ? String(parts[1]) : note, income: income)
        undo = store.spending.entries(at: Date()).last?.id
        amount = ""
        note = ""
        editingNote = false
        focused = false
    }

    var body: some View {
        let hidden = store.budget.hidden
        let cents = TodaySpending.cents(
            amount.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? "")
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("记一笔").font(.title2.bold())
                Spacer()
                Button("完成", action: done)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("收支", selection: $income) {
                        Text("支出").tag(false)
                        Text("收入").tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                    HStack(spacing: 10) {
                        Text("¥").foregroundStyle(.secondary)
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
                    }.font(.system(size: 30, weight: .bold, design: .rounded))
                        .textFieldStyle(.plain).padding(14)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    Group {
                        if hidden { SecureField("备注（选填）", text: $note) }
                        else { TextField("备注（选填）", text: $note) }
                    }.focused($editingNote)
                    if !hidden && !income {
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
                    if !amount.isEmpty && cents == nil {
                        Text("金额须大于 0，不超过 10 亿元，最多两位小数。").font(.caption).foregroundStyle(ember)
                    }
                    if let cents, !hidden {
                        let now = Date()
                        let old = store.engine(at: now)
                        let preview = previewEngine(cents, now)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(income ? "净额增加 " + money(Double(cents) / 100, false)
                                        : "又白干了 " + labor(Double(cents) / 100 / old.wage))
                                .font(.title3.bold())
                            Text(
                                preview.target.map { next in
                                    old.target.map { "回本时间  " + hm($0) + " → " + hm(next) } ?? preview.payoff
                                } ?? preview.payoff
                            )
                            .font(.caption)
                        }.foregroundStyle(income ? jade : gold)
                    }
                    Button(action: submit) {
                        Text("确认记入").font(.headline).foregroundStyle(cents == nil ? Color.white : ink).frame(maxWidth: .infinity, minHeight: 44)
                            .background(income ? jade : ember, in: Capsule())
                    }.buttonStyle(.plain).opacity(cents == nil ? 0.65 : 1).disabled(cents == nil)
                    let book = store.spending
                    TimelineView(.everyMinute) { tick in
                        let entries = book.entries(at: tick.date)
                        if !entries.isEmpty {
                            LazyVStack(spacing: 12) {
                                ForEach(entries.reversed()) { item in
                                    HStack {
                                        EntryRow(item: item, hidden: hidden)
                                        if undo == item.id {
                                            Button("撤销") {
                                                store.delete(item.id)
                                                undo = nil
                                            }.accessibilityLabel("已记入 · 撤销")
                                        } else {
                                            Button(role: .destructive) {
                                                store.delete(item.id)
                                            } label: {
                                                Image(systemName: "trash").padding(5)
                                            }.buttonStyle(.plain).accessibilityLabel("删除这笔记录")
                                        }
                                    }
                                }
                                Divider()
                                LabeledContent("今天共 \(entries.count) 笔", value: money(
                                    entries.reduce(0) { $0 + $1.signedAmount }, hidden, signed: true))
                                    .font(.caption).foregroundStyle(.secondary)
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
        copy.add(cents: cents, note: "", income: income, at: now)
        return BurnEngine(store.budget, at: now, spending: copy)
    }
}
