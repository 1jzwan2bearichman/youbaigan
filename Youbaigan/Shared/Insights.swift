import SwiftUI

struct Breakdown: View {
    let e: BurnEngine
    @LocalState private var costs = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if e.workingDay {
                Picker("明细", selection: $costs) {
                    Text("为谁打工").tag(false)
                    Text("支出明细").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            if costs || !e.workingDay {
                LabeledContent("全天成本", value: money(e.daily, e.config.hidden)).bold()
                if e.fixedDaily > 0 {
                    LabeledContent("固定开支", value: speed(e.rate, e.config.hidden)).font(.caption).foregroundStyle(
                        .secondary)
                }
                Costs(e: e)
            } else {
                ForEach(Array(e.segments.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        Text(row.start.map { hm($0) } ?? "超出").font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).frame(width: 42, alignment: .leading)
                        Circle().fill(row.personal ? jade : gold).frame(width: 6, height: 6)
                        Text(row.name).lineLimit(1)
                        Spacer(minLength: 3)
                        Text(labor(row.duration)).bold().lineLimit(1).minimumScaleFactor(0.7)
                    }.foregroundStyle(row.personal ? jade : .white)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Journal: View {
    @ObservedObject var store: Store
    var onClose: (() -> Void)? = nil
    @Environment(\.dismiss) var dismiss
    @LocalState private var date = Date()
    @LocalState private var weekly = false
    @LocalState private var confirm = false
    private var cal: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }
    var body: some View {
        let unit: Calendar.Component = weekly ? .weekOfYear : .month
        let span = cal.dateInterval(of: unit, for: date)!
        let days = cal.dateComponents([.day], from: span.start, to: span.end).day!
        let startKey = BudgetConfig.key(span.start, cal)
        let endKey = BudgetConfig.key(cal.date(byAdding: .day, value: max(0, days - 1), to: span.start)!, cal)
        let rows = store.history.filter { $0.id >= startKey && $0.id <= endKey }
        let times = rows.compactMap(\.payoffMinute)
        let hidden = store.budget.hidden
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("打工日历").font(.title.bold())
                    Spacer()
                    Button("完成") { if let onClose { onClose() } else { dismiss() } }
                }
                if !store.status.isEmpty { Text(store.status).font(.caption).foregroundStyle(gold) }
                Toggle("保存每日汇总到本机", isOn: $store.archive)
                if store.archive {
                    Toggle("同时保留消费明细", isOn: $store.keepDetails)
                    Text("仅统计有记录的日期，今天按下班估算。").font(.caption).foregroundStyle(
                        .secondary)
                }
                Picker("周期", selection: $weekly) {
                    Text("月报").tag(false)
                    Text("周报").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                HStack {
                    Button {
                        date = cal.date(byAdding: unit, value: -1, to: date)!
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    Spacer()
                    Text(
                        weekly ? BudgetConfig.key(span.start) : String(BudgetConfig.key(span.start).prefix(7)))
                    Spacer()
                    Button {
                        date = cal.date(byAdding: unit, value: 1, to: date)!
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 9) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                        Text($0).foregroundStyle(.secondary)
                    }
                    ForEach((-((cal.component(.weekday, from: span.start) + 5) % 7))..<0, id: \.self) { _ in
                        Color.clear.frame(height: 1)
                    }
                    ForEach(0..<days, id: \.self) { i in
                        let day = cal.date(byAdding: .day, value: i, to: span.start)!
                        let row = rows.first { $0.id == BudgetConfig.key(day) }
                        let color =
                            row.map { !$0.work ? Color.gray : $0.pay >= $0.fixed + $0.extra ? jade : ember }
                            ?? Color.clear
                        Button {
                            date = day
                        } label: {
                            Text("\(cal.component(.day,from:day))").frame(width: 31, height: 31)
                                .background(color.opacity(0.45), in: Circle())
                                .overlay(
                                    Circle().stroke(cal.isDate(day, inSameDayAs: date) ? Color.white : .clear))
                        }.buttonStyle(.plain).accessibilityIdentifier("day-\(i+1)")
                    }
                }
                Text("绿 可回本　橙 未覆盖　灰 休息").font(.caption)
                if rows.isEmpty {
                    Text("这段时间还没有记录").foregroundStyle(.secondary)
                } else {
                    totals(rows, hidden)
                    if let earliest = times.min() {
                        LabeledContent("平均回本", value: clock(times.reduce(0, +) / times.count))
                        LabeledContent(
                            "最早回本",
                            value: (rows.first { $0.payoffMinute == earliest }?.id ?? "") + "  " + clock(earliest)
                        )
                    }
                    if let row = rows.first(where: { $0.id == BudgetConfig.key(date) }) {
                        Divider()
                        Text(row.id).bold()
                        LabeledContent("预计结余", value: money(row.pay - row.fixed - row.extra, hidden))
                        ForEach(row.details ?? []) { p in
                            LabeledContent(hidden ? "••••" : p.note, value: money(Double(p.cents) / 100, hidden))
                        }
                    }
                }
                if !store.history.isEmpty {
                    Button("清除本机历史", role: .destructive) { confirm = true }.confirmationDialog(
                        "清除所有历史汇总与明细？", isPresented: $confirm
                    ) {
                        Button("清除", role: .destructive) {
                            store.archive = false
                            store.history = []
                        }
                    }
                }
            }.padding(22)
        }.preferredColorScheme(.dark).background(ink)
            #if os(macOS)
                .frame(width: 430, height: 600)
            #endif
    }
    func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    @ViewBuilder func totals(_ rows: [DayReport], _ hidden: Bool) -> some View {
        let pay = rows.reduce(0) { $0 + $1.pay }
        let cost = rows.reduce(0) { $0 + $1.fixed + $1.extra }
        LabeledContent("预计收入", value: money(pay, hidden)).accessibilityIdentifier("summary-pay")
        LabeledContent("全天成本合计", value: money(cost, hidden))
        LabeledContent("其中临时消费", value: money(rows.reduce(0) { $0 + $1.extra }, hidden))
        LabeledContent("预计结余", value: money(pay - cost, hidden)).foregroundStyle(
            pay >= cost ? jade : ember)
        LabeledContent(
            "覆盖全天的工作日", value: "\(rows.filter{$0.work && $0.pay >= $0.fixed+$0.extra}.count) 天")
        LabeledContent("为自己打工", value: labor(rows.reduce(0) { $0 + $1.personal }))
    }
}

struct ShiftOptions: View {
    @Binding var c: BudgetConfig
    @LocalState var date = Date()
    var body: some View {
        Picker(
            "工作制",
            selection: Binding(
                get: { c.rota ?? (c.weekdaysOnly ? "双休" : "每天") },
                set: {
                    c.rota = $0
                    c.weekdaysOnly = $0 != "每天"
                    if c.longWeek == nil { c.longWeek = Date() }
                })
        ) {
            ForEach(["双休", "单休", "大小周", "每天"], id: \.self) { Text($0) }
        }
        if c.rota == "大小周" {
            DatePicker(
                "周六上班的那周任选一天", selection: Binding(get: { c.longWeek ?? Date() }, set: { c.longWeek = $0 }),
                displayedComponents: .date)
        }
        if let rest = c.restDay, Calendar.current.isDateInToday(rest) {
            Button("取消旧版的今日休息安排") { c.restDay = nil }
        }
        DisclosureGroup("临时调休") {
            DatePicker("日期", selection: $date, displayedComponents: .date)
            let key = BudgetConfig.key(date)
            Picker(
                "当日安排",
                selection: Binding(
                    get: { c.overrides?[key].map { $0 ? 1 : 2 } ?? 0 },
                    set: { value in
                        var changes = c.overrides ?? [:]
                        changes[key] = value == 0 ? nil : value == 1
                        c.overrides = changes
                        if let rest = c.restDay, Calendar.current.isDate(rest, inSameDayAs: date) {
                            c.restDay = nil
                        }
                    })
            ) {
                Text("按工作制").tag(0)
                Text("上班").tag(1)
                Text("休息").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
        }
    }
}

struct Victory: View {
    @Environment(\.accessibilityReduceMotion) var reduce
    @LocalState private var burst = false
    var body: some View {
        Label("回本啦！接下来为自己打工", systemImage: "sparkles").font(.headline).foregroundStyle(jade)
            .overlay {
                if !reduce {
                    ForEach(0..<16, id: \.self) { i in
                        Circle().fill(i.isMultiple(of: 2) ? jade : gold).frame(width: 5, height: 5)
                            .offset(y: burst ? -90 : -14).rotationEffect(.degrees(Double(i) * 22.5)).opacity(
                                burst ? 0 : 1)
                    }
                }
            }.onAppear { withAnimation(.easeOut(duration: 1.2)) { burst = true } }
            .allowsHitTesting(false)
    }
}
