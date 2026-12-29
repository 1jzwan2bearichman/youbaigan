import Foundation

struct Expense: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var amount = 0.0
}

struct BudgetConfig: Codable, Equatable {
    var salary = 0.0
    var days = 21.75
    var start = 540
    var end = 1080
    var weekdaysOnly = true
    var lunchEnabled = true
    var lunchStart = 720
    var lunchEnd = 780
    var restDay: Date?
    var rota: String?
    var longWeek: Date?
    var overrides: [String: Bool]?
    var voice: String?
    var theme: String?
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
        rota = try box.decodeIfPresent(String.self, forKey: .rota)
        longWeek = try box.decodeIfPresent(Date.self, forKey: .longWeek)
        overrides = try box.decodeIfPresent([String: Bool].self, forKey: .overrides)
        voice = try box.decodeIfPresent(String.self, forKey: .voice)
        theme = try box.decodeIfPresent(String.self, forKey: .theme)
        restDay = try box.decodeIfPresent(Date.self, forKey: .restDay)
        items = try box.decodeIfPresent([Expense].self, forKey: .items) ?? items
        hidden = try box.decodeIfPresent(Bool.self, forKey: .hidden) ?? hidden
        ready = try box.decodeIfPresent(Bool.self, forKey: .ready) ?? ready
    }
}

// One local day only. Keep transactions separate from editable monthly settings.
struct TodaySpending: Codable {
    struct Purchase: Identifiable, Codable, Equatable {
        let id: UUID
        let cents: Int
        let note: String
        // Before income was supported all entries were expenses.
        let income: Bool?
        var isIncome: Bool { income == true }
        var signedAmount: Double { Double(cents) / 100 * (isIncome ? 1 : -1) }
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
        Double(entries(at: now, calendar: calendar).filter { !$0.isIncome }.reduce(0) { $0 + $1.cents }) / 100
    }

    mutating func add(cents: Int, note: String, income: Bool = false, at now: Date, calendar: Calendar = .current, id:UUID = UUID()) {
        guard (1...100_000_000_000).contains(cents) else { return }
        purchases = entries(at: now, calendar: calendar)
        day = now
        purchases.append(Purchase(id: id, cents: cents,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines), income: income ? true : nil))
    }

    mutating func remove(_ id: UUID) {
        purchases.removeAll { $0.id == id }
    }

    mutating func replaceEntries(_ items: [Purchase], at now: Date) {
        day = items.isEmpty ? nil : now
        purchases = items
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
    let fixedDaily, fixedBurned, recorded, income: Double
    let entries: [TodaySpending.Purchase]
    let workSeconds, workedSeconds, workProgress: Double
    let shiftStart, shiftEnd, pauseStart, pauseEnd: Date
    let stage: Stage
    let target: Date?
    var workingDay: Bool { stage != .weekend && stage != .rest }
    var net: Double { earned - burned }
    var balance: Balance { net < 0 ? .negative : net > 0 ? .positive : .zero }
    var covered: Bool { (daily > 0 && income >= daily) || (target.map { date >= $0 } ?? false) }
    var remaining: Double { covered ? 0 : max(0, daily - earned) }
    var progress: Double { daily > 0 ? (covered ? 1 : min(1.0.nextDown, earned / daily)) : 0 }
    var percent: String { daily > 0 ? "\(Int(floor(progress * 100)))%" : "—" }
    var coverage: String { !workingDay ? "休息日" : daily > 0 ? "全天覆盖 " + percent : "零预算" }
    func share(_ item: Expense) -> Double { config.cost > 0 ? item.amount / config.cost : 0 }
    func flameLoss(after previous: Bool) -> Bool { abs(net) <= 1 ? previous : net < 0 }

    init(_ c: BudgetConfig, at now: Date, calendar cal: Calendar = .current, spending: TodaySpending = .init()) {
        config = c
        date = now
        calendar = cal
        let day = cal.dateInterval(of: .day, for: now)!
        entries = spending.entries(at: now, calendar: cal)
        income = Double(entries.reduce(0) { $0 + ($1.isIncome ? $1.cents : 0) }) / 100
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

        shiftStart = start
        shiftEnd = end
        pauseStart = pause
        pauseEnd = resume
        if let off = c.offStage(now, cal) { stage = off }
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
        earned = dayPay * workProgress + income

        // Invert the same two paid intervals. Exact noon belongs to the first interval.
        let uncovered = daily - income
        if paid && uncovered > 0 && uncovered <= dayPay {
            let required = min(workSeconds, uncovered / dayPay * workSeconds)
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
        if income >= daily { return "收入已覆盖全天成本" }
        guard let target else { return workingDay ? "今天工资不够回本" : stage.rawValue + " · 不计薪" }
        let clock = String(format: "%02d:%02d", calendar.component(.hour, from: target), calendar.component(.minute, from: target))
        return covered ? "已于 \(clock) 回本" : "预计 \(clock) 回本"
    }
    var detail: String {
        if !workingDay { return "休息也是生活的一部分" }
        if daily == 0 { return "无须回本" }
        if config.hidden || remaining == 0 { return coverage }
        return coverage + String(format: " · 还差¥%.2f", remaining)
    }
    var line: String {
        if config.voice == "极简" { return "" }
        if config.voice == "温柔" {
            if !workingDay { return "今天留点时间给自己。" }
            if covered { return "今天的生活费攒够了，辛苦啦。" }
            if stage == .after { return "今天就到这里，早点休息。" }
            return stage == .lunch ? "慢慢吃，好好休息。" : "按自己的节奏来。"
        }
        if stage == .before { return "人还没醒，房租已经开始跑了。" }
        if stage == .after { return covered ? "今天没白干，收工！" : "今天辛苦了，明天再说。" }
        if covered && recorded > 0 { return "花过了，也赚回来了。" }
        if stage == .lastHour && calendar.component(.weekday, from:date) == 6 { return "再烧一会儿，就能换个地方烧了。" }
        if daily == 0 { return "今天的预算是零。" }
        if !workingDay { return "你放假了，生活费没有。" }
        if covered { return "今天的生活费，拿下了。" }
        if stage == .lunch { return "工资午休中，生活费没休息。" }
        if progress > 0.9 { return "再坚持一会儿，就轮到给自己打工了。" }
        if balance == .negative { return "人还没回本，钱已经先走了。" }
        return "暂时跑赢了生活，别急着点奶茶。"
    }
}

extension BudgetConfig {
    static func key(_ date: Date, _ cal: Calendar = .current) -> String {
        let parts = cal.dateComponents([.year,.month,.day], from:date)
        return String(format:"%04d-%02d-%02d",parts.year!,parts.month!,parts.day!)
    }

    func offStage(_ day: Date, _ cal: Calendar) -> BurnEngine.Stage? {
        if let work = overrides?[Self.key(day, cal)] { return work ? nil : .rest }
        if let restDay, cal.isDate(restDay,inSameDayAs:day) { return .rest }
        let weekday = cal.component(.weekday,from:day)
        switch rota {
        case "每天": return nil
        case "单休": return weekday == 1 ? .weekend : nil
        case "大小周":
            if weekday == 1 { return .weekend }
            guard weekday == 7 else { return nil }
            let anchor = longWeek ?? Date(timeIntervalSince1970:0)
            let monday = cal.date(byAdding:.day,value:-((cal.component(.weekday,from:anchor)+5)%7),to:anchor)!
            let delta = cal.dateComponents([.day],from:cal.startOfDay(for:monday),to:cal.startOfDay(for:day)).day!
            return Int(floor(Double(delta)/7)).isMultiple(of:2) ? nil : .weekend
        default: return weekdaysOnly && [1,7].contains(weekday) ? .weekend : nil
        }
    }
}

func labor(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0 分钟" }
    if seconds < 59.999 { return "不到 1 分钟" }
    let minutes = Int(min(1e15,(seconds / 60).rounded()))
    return (minutes >= 60 ? "\(minutes/60) 小时" : "") + (minutes%60 > 0 ? "\(minutes%60) 分钟" : "")
}

func hm(_ date: Date, _ cal: Calendar = .current) -> String {
    String(format:"%02d:%02d",cal.component(.hour,from:date),cal.component(.minute,from:date))
}

extension BurnEngine {
    var surplus: Double { earned - daily }
    var ownSeconds: Double { workingDay && wage > 0 ? min(workedSeconds, max(0,surplus / wage)) : 0 }
    struct Segment {
        let name: String
        let start: Date?
        let duration: Double
        let endSeconds: Double
        let personal: Bool
    }
    // Allocate paid time only. The next segment at noon starts after the break.
    var segments: [Segment] {
        guard workingDay, wage > 0 else { return [] }
        var rows = [Segment]()
        var used = 0.0
        var credit = income
        let first = pauseStart.timeIntervalSince(shiftStart)
        func append(_ name:String, _ amount:Double, personal:Bool = false) {
            guard amount > 0 else { return }
            let offset = personal ? 0 : min(credit, amount)
            credit -= offset
            guard amount > offset else { return }
            let clock = used < first - 0.000001 ? shiftStart.addingTimeInterval(used) : pauseEnd.addingTimeInterval(max(0,used-first))
            let seconds = (amount - offset) / wage
            rows.append(Segment(name:name,start:used < workSeconds ? clock : nil,duration:seconds,endSeconds:used+seconds,personal:personal))
            used += seconds
        }
        for item in config.items { append(config.hidden ? "固定开支" : item.name,fixedDaily * share(item)) }
        // Manual expenses share one segment per name, in first-appearance order. Income is not a segment.
        var groups = [(name: String, amount: Double)]()
        for item in entries where !item.isIncome {
            let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = note.isEmpty ? "支出" : note
            if let index = groups.firstIndex(where: { $0.name == name }) {
                groups[index].amount += Double(item.cents) / 100
            } else {
                groups.append((name, Double(item.cents) / 100))
            }
        }
        for group in groups { append(config.hidden ? "临时支出" : group.name, group.amount) }
        append("自己", max(0,workSeconds-used)*wage,personal:true)
        return rows
    }
    var allocation: String {
        guard stage == .working || stage == .lastHour,
              let current = segments.first(where: { $0.endSeconds > workedSeconds }) else { return stage.rawValue }
        return "给\(current.name)打工 · 还剩 " + labor(current.endSeconds-workedSeconds)
    }
    var countdown: String {
        guard let target, !covered else { return payoff }
        let s = Int(ceil(target.timeIntervalSince(date)))
        return String(format:"距回本 %02d:%02d:%02d",s/3600,s/60%60,s%60)
    }
}

struct DayReport: Codable, Identifiable, Equatable {
    struct TimelineSegment: Codable, Hashable {
        let name: String
        let startMinute: Int?
        let duration: Double
        let personal: Bool
    }

    let id: String
    let day: Date
    let pay, fixed, extra, personal: Double
    let work: Bool
    let payoffMinute: Int?
    let details: [TodaySpending.Purchase]?
    let timeline: [TimelineSegment]?

    var net: Double { pay - fixed - extra }
    var covered: Bool { pay + 1e-6 >= fixed + extra }
    var payoffText: String {
        if fixed + extra <= 1e-6 { return "无须回本" }
        if !covered { return "当日未回本" }
        if let m = payoffMinute {
            return String(format: "%02d:%02d 回本", m / 60, m % 60)
        }
        return "收入已覆盖"
    }

    init(_ config:BudgetConfig, _ date:Date, _ spending:TodaySpending, keep:Bool, cal:Calendar = .current) {
        day = cal.startOfDay(for:date)
        id = BudgetConfig.key(day,cal)
        var raw = config
        raw.hidden = false
        let endOfDay = cal.dateInterval(of:.day,for:date)!.end.addingTimeInterval(-0.001)
        let e = BurnEngine(raw,at:endOfDay,calendar:cal,spending:spending)
        work = e.workingDay
        let salary = work ? config.salary/config.days : 0
        pay = salary + e.income
        fixed = e.fixedDaily
        extra = e.recorded
        personal = work && e.wage > 0 ? min(e.workSeconds, max(0,(pay-e.daily)/e.wage)) : 0
        if let target = e.target {
            payoffMinute = cal.isDate(target,inSameDayAs:day) ? cal.component(.hour,from:target)*60+cal.component(.minute,from:target) : 1440
        } else { payoffMinute = nil }
        let entries = spending.entries(at:date,calendar:cal)
        details = keep ? entries : nil
        let timelineSpending: TodaySpending
        if keep {
            timelineSpending = spending
        } else {
            var masked = TodaySpending()
            for item in entries {
                masked.add(cents:item.cents,note:item.isIncome ? "" : "临时支出",income:item.isIncome,at:date,calendar:cal)
            }
            timelineSpending = masked
        }
        let te = BurnEngine(raw,at:endOfDay,calendar:cal,spending:timelineSpending)
        timeline = te.segments.map { seg in
            let startMin = seg.start.map { cal.component(.hour,from:$0)*60 + cal.component(.minute,from:$0) }
            return TimelineSegment(name:seg.name,startMinute:startMin,duration:seg.duration,personal:seg.personal)
        }
    }

    func resolvedTimeline(using budget: BudgetConfig, cal: Calendar = .current) -> [TimelineSegment] {
        if let timeline { return timeline }
        guard work else { return [] }
        var raw = budget
        raw.hidden = false
        var overrides = raw.overrides ?? [:]
        overrides[id] = true
        raw.overrides = overrides
        var synthetic = TodaySpending()
        if let details {
            for item in details {
                synthetic.add(cents:item.cents,note:item.note,income:item.isIncome,at:day,calendar:cal)
            }
        } else if extra > 0 {
            synthetic.add(cents:Int((extra * 100).rounded()),note:"临时支出",income:false,at:day,calendar:cal)
        }
        let incomeSum = synthetic.entries(at:day,calendar:cal).filter(\.isIncome).reduce(0.0) { $0 + Double($1.cents) / 100 }
        let salaryPerDay = max(0, pay - incomeSum)
        if salaryPerDay > 0 {
            raw.salary = salaryPerDay * raw.days
        }
        if raw.valid, let interval = cal.dateInterval(of:.day,for:day) {
            let e = BurnEngine(raw,at:interval.end.addingTimeInterval(-0.001),calendar:cal,spending:synthetic)
            return e.segments.map { seg in
                let startMin = seg.start.map { cal.component(.hour,from:$0)*60 + cal.component(.minute,from:$0) }
                return TimelineSegment(name:seg.name,startMinute:startMin,duration:seg.duration,personal:seg.personal)
            }
        }
        return []
    }
}
