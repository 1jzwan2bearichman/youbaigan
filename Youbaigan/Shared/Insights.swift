import SwiftUI

struct Breakdown: View {
    let e: BurnEngine
    @LocalState private var costs = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if e.workingDay {
                if !costs, let latest = e.entries.last {
                    EntryRow(item: latest, hidden: e.config.hidden)
                }
                Picker("明细", selection: $costs) {
                    Text("为谁打工").tag(false)
                    Text("支出明细").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
            }
            if costs || !e.workingDay {
                LabeledContent("全天成本", value: money(e.daily, e.config.hidden)).bold()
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
    @LocalState private var date: Date
    @LocalState private var confirm = false
    init(store: Store, onClose: (() -> Void)? = nil, initialDate: Date = Date()) {
        self.store = store
        self.onClose = onClose
        _date = State(initialValue: initialDate)
    }
    private var cal: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }
    var body: some View {
        let span = cal.dateInterval(of: .month, for: date)!
        let days = cal.dateComponents([.day], from: span.start, to: span.end).day!
        let startKey = BudgetConfig.key(span.start, cal)
        let endKey = BudgetConfig.key(cal.date(byAdding: .day, value: max(0, days - 1), to: span.start)!, cal)
        let todayKey = BudgetConfig.key(Date(), cal)
        let rowsByKey: [String: DayReport] = {
            var map = Dictionary(
                store.history.filter { $0.id >= startKey && $0.id <= endKey }.map { ($0.id, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            if store.budget.ready, todayKey >= startKey, todayKey <= endKey {
                map[todayKey] = DayReport(store.budget, Date(), store.spending, keep: true, cal: cal)
            }
            return map
        }()
        let selectedKey = BudgetConfig.key(date, cal)
        let selectedRow = rowsByKey[selectedKey]
        let hidden = store.budget.hidden

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("盈亏日历").font(.title.bold())
                    Spacer()
                    Button("完成") { if let onClose { onClose() } else { dismiss() } }
                }
                if !store.status.isEmpty { Text(store.status).font(.caption).foregroundStyle(gold) }
                Toggle("保存每日汇总到本机", isOn: $store.archive)
                if store.archive {
                    Toggle("同时保留收支明细", isOn: $store.keepDetails)
                    Text("仅使用本机记录，今天按下班估算。").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        date = cal.date(byAdding: .month, value: -1, to: date)!
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    Spacer()
                    Text(String(BudgetConfig.key(span.start, cal).prefix(7))).font(.headline.monospacedDigit())
                    Spacer()
                    Button {
                        date = cal.date(byAdding: .month, value: 1, to: date)!
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                        Text($0).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach((-((cal.component(.weekday, from: span.start) + 5) % 7))..<0, id: \.self) { _ in
                        Color.clear.frame(height: 1)
                    }
                    ForEach(0..<days, id: \.self) { i in
                        let day = cal.date(byAdding: .day, value: i, to: span.start)!
                        let key = BudgetConfig.key(day, cal)
                        dayCell(
                            day: day,
                            index: i,
                            row: rowsByKey[key],
                            isSelected: cal.isDate(day, inSameDayAs: date),
                            hidden: hidden
                        )
                    }
                }
                HStack(spacing: 12) {
                    Label { Text("回本") } icon: { Circle().fill(jade).frame(width: 7, height: 7) }
                    Label { Text("白干") } icon: { Circle().fill(ember).frame(width: 7, height: 7) }
                    Spacer()
                    Text("点击日期回看明细").foregroundStyle(.secondary)
                }.font(.caption)

                if let row = selectedRow {
                    dayDetail(row, isToday: row.id == todayKey, hidden: hidden)
                } else {
                    Text("\(selectedKey) 暂无本地记录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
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
            }.padding(20)
        }.preferredColorScheme(.dark).background(ink)

    }

    @ViewBuilder
    private func dayCell(day: Date, index: Int, row: DayReport?, isSelected: Bool, hidden: Bool) -> some View {
        let tint: Color = row.map { $0.covered ? jade : ember } ?? .clear
        let bgColor: Color = row == nil ? Color.white.opacity(0.04) : tint.opacity(0.22)
        let strokeColor: Color = isSelected ? Color.white : (row == nil ? .clear : tint.opacity(0.45))
        let numberColor: Color = row == nil ? Color.secondary.opacity(0.65) : .white
        Button {
            date = day
        } label: {
            VStack(spacing: 2) {
                Text("\(cal.component(.day, from: day))")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(numberColor)
                if let row {
                    Text(compactNet(row.net, hidden))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(row.covered ? jade : ember)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                } else {
                    Text(" ")
                        .font(.system(size: 10))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .padding(.horizontal, 2)
            .background(RoundedRectangle(cornerRadius: 8).fill(bgColor))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(strokeColor, lineWidth: isSelected ? 1.5 : 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("day-\(index + 1)")
    }

    @ViewBuilder
    private func dayDetail(_ row: DayReport, isToday: Bool, hidden: Bool) -> some View {
        let segments = row.resolvedTimeline(using: store.budget, cal: cal)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(row.id).font(.headline.monospacedDigit())
                if isToday {
                    Text("今天")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                Spacer()
                Text(row.covered ? "已回本" : "白干了")
                    .font(.caption.bold())
                    .foregroundStyle(row.covered ? jade : ember)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((row.covered ? jade : ember).opacity(0.18), in: Capsule())
            }

            LabeledContent("当天净额") {
                Text(money(row.net, hidden, signed: true))
                    .bold().monospacedDigit()
                    .foregroundStyle(row.covered ? jade : ember)
            }.accessibilityIdentifier("detail-net")

            LabeledContent("回本时间", value: row.payoffText)
                .accessibilityIdentifier("detail-payoff")

            Divider()

            Text("为谁打工").font(.subheadline.bold()).foregroundStyle(.secondary)
            if segments.isEmpty {
                Text(row.work ? "无打工时间轴数据" : "休息日，无打工时间轴")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    HStack(spacing: 8) {
                        Text(seg.startMinute.map { clock($0) } ?? "超出")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .leading)
                        Circle().fill(seg.personal ? jade : gold).frame(width: 6, height: 6)
                        Text(hidden ? (seg.personal ? "自己" : "••••") : seg.name).lineLimit(1)
                        Spacer(minLength: 3)
                        Text(labor(seg.duration)).bold().lineLimit(1).minimumScaleFactor(0.7)
                    }.foregroundStyle(seg.personal ? jade : .white)
                }
            }

            Divider()

            Text("当天记录").font(.subheadline.bold()).foregroundStyle(.secondary)
            if let details = row.details {
                if details.isEmpty {
                    Text("当天无额外收支记录").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(details) { p in
                        EntryRow(item: p, hidden: hidden)
                    }
                }
            } else {
                Text("未保存当天收支明细").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    private func compactNet(_ value: Double, _ hidden: Bool) -> String {
        if hidden { return "•••" }
        let absVal = abs(value)
        if absVal < 0.005 { return "¥0" }
        let sign = value < 0 ? "−" : "+"
        if absVal >= 10000 {
            return String(format: "%@¥%.1f万", sign, absVal / 10000)
        }
        if absVal < 1 {
            return String(format: "%@¥%.1f", sign, absVal)
        }
        return "\(sign)¥\(Int(absVal.rounded()))"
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
