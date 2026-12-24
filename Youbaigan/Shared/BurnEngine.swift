import Foundation

struct Expense: Codable, Identifiable {
    var id = UUID()
    var name: String
    var amount = 0.0
}

struct BudgetConfig: Codable {
    var salary = 0.0
    var days = 21.75
    var start = 540
    var end = 1080
    var weekdaysOnly = true
    var items = ["房租","车贷","吃饭","其他"].map { Expense(name: $0) }
    var hidden = false
    var ready = false
    var cost: Double { items.reduce(0) { $0 + $1.amount } }
    var validPay: Bool {
        (0.01...1e9).contains(salary) && (1...31).contains(days) && start >= 0 && end > start && end <= 1440
    }
    var valid: Bool {
        validPay && cost <= 1e9 && items.allSatisfy {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.amount >= 0
        }
    }
    static var storage: UserDefaults {
        #if os(iOS)
        return UserDefaults(suiteName: "group.cn.hookedstudio.youbaigan") ?? .standard
        #else
        return .standard
        #endif
    }
    static func load() -> Self {
        guard let data = storage.data(forKey: "budget.v1"),
              let value = try? JSONDecoder().decode(Self.self, from: data), value.valid else { return Self() }
        return value
    }
    func save() {
        if valid, let data = try? JSONEncoder().encode(self) { Self.storage.set(data, forKey: "budget.v1") }
    }
}

struct BurnEngine {
    let config: BudgetConfig
    let date: Date
    let rate, wage, earned, burned, daily, survivalDays: Double
    let workingDay: Bool
    let target: Date?
    var net: Double { earned - burned }
    var progress: Double { daily == 0 ? 1 : min(1, earned / daily) }
    var percent: String { "\(Int(floor(progress * 100)))%" }
    func share(_ item: Expense) -> Double { config.cost > 0 ? item.amount / config.cost : 0 }
    func loss(after previous: Bool) -> Bool { abs(net) <= 1 ? previous : net < 0 }

    init(_ c: BudgetConfig, at now: Date, calendar cal: Calendar = .current) {
        config = c
        date = now
        let midnight = cal.startOfDay(for: now)
        let count = cal.range(of: .day, in: .month, for: now)!.count
        daily = c.cost / Double(count)
        rate = daily / 86400
        burned = rate * now.timeIntervalSince(midnight)
        workingDay = !c.weekdaysOnly || ![1,7].contains(cal.component(.weekday, from: now))
        let duration = Double(c.end - c.start) * 60
        wage = c.validPay ? c.salary / c.days / duration : 0
        survivalDays = c.validPay ? c.cost / c.salary * c.days : 0
        let start = cal.date(bySettingHour: c.start / 60, minute: c.start % 60, second: 0, of: now) ?? midnight
        let elapsed = min(duration, max(0, now.timeIntervalSince(start)))
        earned = workingDay ? elapsed * wage : 0
        if daily == 0 { target = midnight }
        else if workingDay && wage > 0 && daily / wage <= duration + 1e-7 {
            target = start.addingTimeInterval(min(duration, daily / wage))
        } else { target = nil }
    }

    var payoff: String {
        if daily == 0 { return "今日零预算" }
        guard let target else { return workingDay ? "今天工资不够回本" : "休息日 · 今天不计薪" }
        let calendar = Calendar.current
        let clock = String(format: "%02d:%02d", calendar.component(.hour, from: target), calendar.component(.minute, from: target))
        return date >= target ? "已于 \(clock) 回本" : "\(clock) 回本"
    }
    var detail: String {
        guard let target else { return workingDay ? "全天工资低于全天预算" : "工资歇班，房租照常上班。" }
        let minutes = Int(ceil(target.timeIntervalSince(date) / 60))
        return minutes > 0 ? "还差 \(minutes / 60) 小时 \(minutes % 60) 分" : "全天预算已覆盖"
    }
    var line: String {
        if daily == 0 { return "今天的预算是零。" }
        if !workingDay { return "你放假了，生活费没有。" }
        if progress >= 1 { return "今天的生活费，拿下了。" }
        if progress > 0.9 { return "再坚持一会儿，就轮到给自己打工了。" }
        if net < 0 { return "人还没回本，钱已经先走了。" }
        return "暂时跑赢了生活，别急着点奶茶。"
    }
}
