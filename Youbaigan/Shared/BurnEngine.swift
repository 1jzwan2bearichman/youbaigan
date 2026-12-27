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
    var lunchEnabled = true
    var lunchStart = 720
    var lunchEnd = 780
    var restDay: Date?
    var items = ["房租","车贷","吃饭","其他"].map { Expense(name: $0) }
    var hidden = false
    var ready = false
    var cost: Double { items.reduce(0) { $0 + $1.amount } }
    var lunchMinutes: Int {
        lunchEnabled ? max(0, min(end, lunchEnd) - max(start, lunchStart)) : 0
    }
    var validSchedule: Bool {
        guard start >= 0, end > start, end <= 1440 else { return false }
        if !lunchEnabled { return true }
        return lunchStart >= 0 && lunchEnd <= 1440 && lunchEnd > lunchStart && end - start > lunchMinutes
    }
    var validPay: Bool {
        (0.01...1e9).contains(salary) && (1...31).contains(days) && validSchedule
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

// Keep the v1 storage key and the synthesized memberwise initializer.
extension BudgetConfig {
    init(from decoder: Decoder) throws {
        self.init()
        let box = try decoder.container(keyedBy: CodingKeys.self)
        salary = try box.decode(Double.self, forKey: .salary)
        days = try box.decodeIfPresent(Double.self, forKey: .days) ?? days
        start = try box.decodeIfPresent(Int.self, forKey: .start) ?? start
        end = try box.decodeIfPresent(Int.self, forKey: .end) ?? end
        weekdaysOnly = try box.decodeIfPresent(Bool.self, forKey: .weekdaysOnly) ?? weekdaysOnly
        lunchStart = try box.decodeIfPresent(Int.self, forKey: .lunchStart) ?? lunchStart
        lunchEnd = try box.decodeIfPresent(Int.self, forKey: .lunchEnd) ?? lunchEnd
        // A legacy shift entirely inside noon would otherwise lose its configuration.
        lunchEnabled = try box.decodeIfPresent(Bool.self, forKey: .lunchEnabled) ?? validSchedule
        restDay = try box.decodeIfPresent(Date.self, forKey: .restDay)
        items = try box.decodeIfPresent([Expense].self, forKey: .items) ?? items
        hidden = try box.decodeIfPresent(Bool.self, forKey: .hidden) ?? hidden
        ready = try box.decodeIfPresent(Bool.self, forKey: .ready) ?? ready
    }
}

// One local day only. Keep transactions separate from editable monthly settings.
struct TodaySpending: Codable {
    struct Purchase: Identifiable, Codable {
        let id: UUID
        let cents: Int
        let note: String
    }
    private static let key = "today.spending.v1"
    private var day: Date?
    private var purchases: [Purchase] = []

    static func cents(_ input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard text.range(of: #"^[0-9]{1,10}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              amount > 0, amount <= 1_000_000_000 else { return nil }
        return NSDecimalNumber(decimal: amount * 100).intValue
    }

    func entries(at now: Date, calendar: Calendar = .current) -> [Purchase] {
        guard let day, calendar.isDate(day, inSameDayAs: now) else { return [] }
        return purchases
    }

    func total(at now: Date, calendar: Calendar = .current) -> Double {
        Double(entries(at: now, calendar: calendar).reduce(0) { $0 + $1.cents }) / 100
    }

    mutating func add(cents: Int, note: String, at now: Date, calendar: Calendar = .current) {
        guard (1...100_000_000_000).contains(cents) else { return }
        purchases = entries(at: now, calendar: calendar)
        day = now
        purchases.append(Purchase(id: UUID(), cents: cents,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    mutating func remove(_ id: UUID) {
        purchases.removeAll { $0.id == id }
    }

    static func load(from storage: UserDefaults = BudgetConfig.storage) -> Self {
        guard let data = storage.data(forKey: key),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save(to storage: UserDefaults = BudgetConfig.storage) {
        if purchases.isEmpty { storage.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(self) { storage.set(data, forKey: Self.key) }
    }

    mutating func expire(at now: Date, calendar: Calendar = .current) -> Bool {
        guard let day, !calendar.isDate(day, inSameDayAs: now) else { return false }
        self = Self()
        return true
    }
}

struct BurnEngine {
    enum Stage: String {
        case before = "上班前", working = "工作中", lunch = "午休中", lastHour = "最后一小时"
        case after = "下班后", weekend = "周末", rest = "今天休息"
    }
    enum Balance { case negative, zero, positive }
    let config: BudgetConfig
    let date: Date
    private let calendar: Calendar
    let rate, wage, earned, burned, daily, survivalDays: Double
    let fixedDaily, fixedBurned, recorded: Double
    let workSeconds, workedSeconds, workProgress: Double
    let stage: Stage
    let target: Date?
    var workingDay: Bool { stage != .weekend && stage != .rest }
    var net: Double { earned - burned }
    var balance: Balance { net < 0 ? .negative : net > 0 ? .positive : .zero }
    var covered: Bool { target.map { date >= $0 } ?? false }
    var remaining: Double { covered ? 0 : max(0, daily - earned) }
    var progress: Double { daily > 0 ? (covered ? 1 : min(1.0.nextDown, earned / daily)) : 0 }
    var percent: String { daily > 0 ? "\(Int(floor(progress * 100)))%" : "—" }
    var coverage: String { daily > 0 ? "全天覆盖 " + percent : "零预算" }
    func share(_ item: Expense) -> Double { config.cost > 0 ? item.amount / config.cost : 0 }
    func flameLoss(after previous: Bool) -> Bool { abs(net) <= 1 ? previous : net < 0 }

    init(_ c: BudgetConfig, at now: Date, calendar cal: Calendar = .current, spending: TodaySpending = .init()) {
        config = c
        date = now
        calendar = cal
        let day = cal.dateInterval(of: .day, for: now)!
        recorded = spending.total(at: now, calendar: cal)
        fixedDaily = c.cost / Double(cal.range(of: .day, in: .month, for: now)!.count)
        daily = fixedDaily + recorded
        rate = fixedDaily / day.duration
        fixedBurned = rate * now.timeIntervalSince(day.start)
        burned = fixedBurned + recorded
        survivalDays = c.validPay ? c.cost / c.salary * c.days : 0

        func clock(_ minute: Int) -> Date {
            if minute == 1440 { return day.end }
            return cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: now) ?? day.start
        }
        let start = clock(c.start)
        let end = clock(c.end)
        let pause = c.lunchMinutes > 0 ? max(start, clock(c.lunchStart)) : end
        let resume = c.lunchMinutes > 0 ? min(end, clock(c.lunchEnd)) : end
        let first = max(0, pause.timeIntervalSince(start))
        let second = max(0, end.timeIntervalSince(resume))
        workSeconds = first + second

        if let rest = c.restDay, cal.isDate(rest, inSameDayAs: now) { stage = .rest }
        else if c.weekdaysOnly && [1,7].contains(cal.component(.weekday, from: now)) { stage = .weekend }
        else if now < start { stage = .before }
        else if now >= end { stage = .after }
        else if now >= pause && now < resume { stage = .lunch }
        else if end.timeIntervalSince(now) <= 3600 { stage = .lastHour }
        else { stage = .working }

        let paid = stage != .rest && stage != .weekend && c.validPay && workSeconds > 0
        let elapsed = min(first, max(0, now.timeIntervalSince(start)))
                    + min(second, max(0, now.timeIntervalSince(resume)))
        workedSeconds = paid ? min(workSeconds, elapsed) : 0
        workProgress = paid ? workedSeconds / workSeconds : 0
        let dayPay = c.validPay ? c.salary / c.days : 0
        wage = workSeconds > 0 ? dayPay / workSeconds : 0
        earned = dayPay * workProgress

        // Invert the same two paid intervals. Exact noon belongs to the first interval.
        if paid && daily > 0 && daily <= dayPay {
            let required = min(workSeconds, daily / dayPay * workSeconds)
            // Do not move an exact break-boundary payoff past lunch due to a rounding bit.
            let needed = abs(required - first) <= first.ulp * 4 ? first : required
            target = needed <= first ? start.addingTimeInterval(needed)
                                    : resume.addingTimeInterval(needed - first)
        } else { target = nil }
    }

    var menuStatus: String {
        workingDay ? stage.rawValue + " · " + payoff : stage.rawValue + " · 不计薪"
    }
    var payoff: String {
        if daily == 0 { return "今日零预算" }
        guard let target else { return workingDay ? "今天工资不够回本" : stage.rawValue + " · 不计薪" }
        let clock = String(format: "%02d:%02d", calendar.component(.hour, from: target), calendar.component(.minute, from: target))
        return covered ? "已于 \(clock) 回本" : "预计 \(clock) 回本"
    }
    var detail: String {
        if daily == 0 { return "无须回本" }
        if config.hidden || remaining == 0 { return coverage }
        return coverage + String(format: " · 还差¥%.2f", remaining)
    }
    var line: String {
        if daily == 0 { return "今天的预算是零。" }
        if !workingDay { return "你放假了，生活费没有。" }
        if covered { return "今天的生活费，拿下了。" }
        if stage == .lunch { return "工资午休中，生活费没休息。" }
        if progress > 0.9 { return "再坚持一会儿，就轮到给自己打工了。" }
        if balance == .negative { return "人还没回本，钱已经先走了。" }
        return "暂时跑赢了生活，别急着点奶茶。"
    }
}
