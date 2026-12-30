import Foundation
var cal = Calendar(identifier:.gregorian)
cal.timeZone = TimeZone(secondsFromGMT:0)!
var c = BudgetConfig(salary:17400,days:21.75,start:540,end:1080)
c.items = [Expense(name:"房租",amount:2325),Expense(name:"吃饭",amount:775)]
func time(_ day:Int,_ hour:Int,_ minute:Int = 0,_ month:Int = 12,_ year:Int = 2026) -> Date {
    cal.date(from:DateComponents(year:year,month:month,day:day,hour:hour,minute:minute))!
}
func at(_ date:Date) -> BurnEngine { BurnEngine(c,at:date,calendar:cal) }
func check(_ v:Double,_ expected:Double) { precondition(abs(v-expected)<1e-7,"\(v) != \(expected)") }
let noon = at(time(24,12))
check(noon.daily,100)
check(noon.wage,100/3600)
check(noon.rate,100/86400)
check(noon.earned,300)
check(noon.burned,50)
check(noon.net,250)
check(noon.share(c.items[0])*noon.burned,37.5)
check(noon.survivalDays,3.875)
precondition(noon.target == time(24,10))
check(at(time(24,9,30)).progress,0.5)
check(at(time(24,23)).earned,800)
check(at(time(25,0)).net,0)
check(at(time(26,13)).earned,0)
precondition(at(time(26,13)).target == nil)
precondition(at(time(24,8)).flameLoss(after:false))
precondition(!noon.flameLoss(after:true))
precondition(at(time(24,0,1)).flameLoss(after:true))
precondition(!at(time(24,0,1)).flameLoss(after:false))
check(at(time(12,12,0,2,2024)).daily,3100/29)
check(at(time(1,0,0,2,2026)).daily,3100/28)
c.weekdaysOnly = false
check(at(time(26,13)).earned,300)
c.items = []
check(at(time(24,0)).progress,0)
c.items = [Expense(name:"超支",amount:31000)]
precondition(at(time(24,12)).target == nil)
c.end = c.start
precondition(!c.valid)
check(at(time(24,12)).wage,0)

c = BudgetConfig(salary:17400)
c.items = [Expense(name:"生活费", amount:12400)]
for (hour, minute, amount, stage) in [
    (8,59,0.0,BurnEngine.Stage.before), (9,0,0,.working), (10,0,100,.working),
    (12,0,300,.lunch), (12,30,300,.lunch), (13,0,300,.working),
    (14,0,400,.working), (15,0,500,.working), (17,0,700,.lastHour),
    (18,0,800,.after), (23,59,800,.after)
] {
    let e = at(time(24,hour,minute))
    check(e.workSeconds,28800)
    check(e.wage,100/3600)
    check(e.earned,amount)
    check(e.workProgress,amount/800)
    precondition(e.stage == stage && e.target == time(24,14))
    print(hour, minute, stage.rawValue, e.earned, e.payoff)
}
let lunch = at(time(24,12,30))
check(lunch.burned,400*12.5/24)
check(lunch.remaining,100)
check(lunch.progress,0.75)
precondition(lunch.net > 0 && lunch.detail.contains("75%") && lunch.detail.contains("100.00"))
precondition(at(time(24,14)).payoff == "已于 14:00 回本")
precondition(at(time(24,19)).burned > at(time(24,18)).burned)
precondition(at(time(26,10)).stage == .weekend)
c.restDay = time(24,10)
precondition(at(time(24,15)).stage == .rest && at(time(24,15)).target == nil)
check(at(time(24,15)).earned,0)
check(at(time(25,15)).earned,500)
c.hidden = true
precondition(!at(time(25,12)).detail.contains("¥"))
c.hidden = false
c.restDay = nil
let midnight = time(24,0)
precondition(at(midnight).balance == .zero)
let tinyLoss = at(midnight.addingTimeInterval(1))
precondition(tinyLoss.net > -1 && tinyLoss.balance == .negative)
let tinyProfit = at(time(24,10,48).addingTimeInterval(1))
precondition(tinyProfit.net < 1 && tinyProfit.balance == .positive)
c.items[0].amount = 9300
precondition(at(time(24,10)).target == time(24,12))
c.items[0].amount = 24800
precondition(at(time(24,10)).target == time(24,18))
c.items[0].amount = 0
let zero = at(time(24,15))
precondition(zero.target == nil && zero.percent != "100%" && zero.progress == 0 && zero.payoff == "今日零预算")
c.items[0].amount = 12400
c.lunchEnabled = false
check(at(time(24,12)).workSeconds,32400)
precondition(at(time(24,10)).target == time(24,13,30))
c.lunchEnabled = true
c.lunchStart = 510
c.lunchEnd = 600
check(at(time(24,9,30)).earned,0)
precondition(at(time(24,9)).target == time(24,14))
c.lunchStart = 1020
c.lunchEnd = 1140
check(at(time(24,17,30)).earned,800)
c.lunchStart = 450
c.lunchEnd = 510
check(at(time(24,12)).workSeconds,32400)
c.lunchEnd = 1140
precondition(!c.valid)
c.lunchEnd = 430
precondition(!c.valid)

let old = #"{"salary":17400,"days":20,"start":540,"end":1080,"weekdaysOnly":false,"items":[{"id":"DBDC2718-D50E-4AAE-A303-3D1F2A246131","name":"房租","amount":3100}],"hidden":true,"ready":true}"#
c = try JSONDecoder().decode(BudgetConfig.self,from:Data(old.utf8))
precondition(c.valid && c.ready && c.hidden && !c.weekdaysOnly && c.lunchEnabled && c.lunchMinutes == 60)
precondition(c.items.first?.name == "房租" && c.cost == 3100)
check(at(time(26,18)).earned,870)
c.lunchEnabled = false
c.restDay = time(24,9)
let restored = try JSONDecoder().decode(BudgetConfig.self,from:JSONEncoder().encode(c))
precondition(!restored.lunchEnabled && restored.restDay == c.restDay && restored.items[0].id == c.items[0].id)
let short = try JSONDecoder().decode(BudgetConfig.self,from:Data(#"{"salary":5000,"start":720,"end":750}"#.utf8))
precondition(short.valid && !short.lunchEnabled)

// v1.1: ¥400 fixed per day + a ¥100 purchase. No transaction changes salary or rate.
c = BudgetConfig(salary: 17400)
c.items = [Expense(name: "房租", amount: 12400)]
var spending = TodaySpending()
let now = time(24, 12)
func snapshot(_ date: Date, _ book: TodaySpending) -> BurnEngine {
    BurnEngine(c, at: date, calendar: cal, spending: book)
}
let original = at(now)
let empty = snapshot(now, spending)
precondition(empty.daily == original.daily && empty.burned == original.burned &&
             empty.target == original.target && empty.progress == original.progress &&
             empty.net == original.net && empty.rate == original.rate)
precondition(TodaySpending.cents(" 12.35 ") == 1235 && TodaySpending.cents("0,01") == 1)
for input in ["", "0", "-5", "1.111", "1e2", "NaN", "1000000001"] {
    precondition(TodaySpending.cents(input) == nil)
}
spending.add(cents: 10000, note: " 午饭 ", at: now, calendar: cal)
let meal = snapshot(now, spending)
check(meal.rate, original.rate)
check(meal.fixedDaily, 400)
check(meal.fixedBurned, 200)
check(meal.recorded, 100)
check(meal.burned, 300)
check(meal.daily, 500)
check(meal.net, 0)
check(meal.progress, 0.6)
check(meal.remaining, 200)
precondition(meal.target == time(24,15) && meal.balance == .zero)
precondition(meal.detail.contains("60%") && meal.detail.contains("200.00"))
precondition(snapshot(time(24,14), spending).covered == false)
precondition(snapshot(time(24,15), spending).covered)
print("¥100 added:", meal.burned, meal.daily, meal.net, meal.percent, meal.payoff)
let suite = "YoubaiganTests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
spending.save(to: defaults)
var restoredBook = TodaySpending.load(from: defaults)
let first = restoredBook.entries(at: now, calendar: cal).first!
precondition(first.note == "午饭" && first.cents == 10000)
check(snapshot(now, restoredBook).daily, 500)
restoredBook.add(cents: 35000, note: "", at: now, calendar: cal)
precondition(snapshot(now, restoredBook).target == nil)
restoredBook.remove(first.id)
check(snapshot(now, restoredBook).recorded, 350)
spending.remove(first.id)
let reverted = snapshot(now, spending)
precondition(reverted.daily == original.daily && reverted.net == original.net &&
             reverted.progress == original.progress && reverted.target == original.target &&
             reverted.burned == original.burned && reverted.remaining == original.remaining)
let tomorrow = time(25,0)
check(snapshot(tomorrow,restoredBook).recorded, 0)
check(snapshot(tomorrow,restoredBook).burned, 0)
check(snapshot(tomorrow,restoredBook).daily, 400)
precondition(restoredBook.entries(at: tomorrow, calendar: cal).isEmpty)
precondition(restoredBook.expire(at: tomorrow, calendar: cal))
restoredBook.save(to: defaults)
precondition(TodaySpending.load(from: defaults).entries(at: now, calendar: cal).isEmpty)
defaults.removePersistentDomain(forName: suite)
precondition(at(time(26,12)).menuStatus == "周末 · 不计薪")
c.restDay = now
precondition(at(now).menuStatus == "今天休息 · 不计薪")
c.restDay = nil
c.items = []
spending.add(cents: 1200, note: "", at: now, calendar: cal)
check(snapshot(now, spending).daily, 12)
check(snapshot(now, spending).rate, 0)
check(snapshot(now, spending).burned, 12)
spending.add(cents: 19, note: "", at: tomorrow, calendar: cal)
check(snapshot(tomorrow, spending).recorded, 0.19)
precondition(spending.entries(at: tomorrow, calendar: cal).count == 1)
print("BurnEngine tests passed")

var plan = BudgetConfig(salary:17400,days:21.75,start:540,end:1080)
plan.items = [Expense(name:"房租",amount:9300),Expense(name:"通勤",amount:3100)]
let shift = BurnEngine(plan,at:time(24,15),calendar:cal)
precondition(shift.segments.map(\.start) == [time(24,9),time(24,13),time(24,14)])
check(shift.ownSeconds,3600)
precondition(labor(35/shift.wage) == "21 分钟")
plan.rota = "大小周"
plan.longWeek = time(24,0)
precondition(plan.offStage(time(26,10),cal) == nil && plan.offStage(time(19,10),cal) == .weekend)
plan.overrides = ["2026-12-26":false,"2026-12-27":true]
precondition(plan.offStage(time(26,10),cal) == .rest && plan.offStage(time(27,10),cal) == nil)
let summary = DayReport(plan,time(24,12),TodaySpending(),keep:false,cal:cal)
precondition(summary.payoffMinute == 840 && summary.details == nil)
check(summary.personal,14400)
print("Shift and report tests passed")
var booked = TodaySpending()
let purchaseID = UUID()
booked.add(cents:3500,note:"咖啡",at:time(24,12),calendar:cal,id:purchaseID)
let report = DayReport(plan,time(24,13),booked,keep:true,cal:cal)
check(report.extra,35)
check(report.personal,219 * 60)
precondition(report.payoffMinute == 14*60+21 && report.details?.first?.id == purchaseID)
let noDetails = DayReport(plan,time(24,13),booked,keep:false,cal:cal)
precondition(noDetails.details == nil && noDetails.extra == 35)
let dayOff = DayReport(plan,time(26,13),booked,keep:true,cal:cal)
precondition(dayOff.extra == 0 && dayOff.personal == 0 && dayOff.pay == 0 && dayOff.payoffMinute == nil)
let roundtrip = try JSONDecoder().decode(BudgetConfig.self,from:JSONEncoder().encode(plan))
precondition(roundtrip.overrides == plan.overrides && roundtrip.longWeek == plan.longWeek)
let restoredReport = try JSONDecoder().decode(DayReport.self,from:JSONEncoder().encode(report))
precondition(restoredReport.details?.first?.note == "咖啡")
plan.rota = "单休"
plan.overrides = nil
precondition(plan.offStage(time(26,12),cal) == nil && plan.offStage(time(27,12),cal) == .weekend)
plan.items = [Expense(name:"A",amount:31000),Expense(name:"B",amount:3100)]
let deficit = BurnEngine(plan,at:time(24,18),calendar:cal)
precondition(deficit.target == nil && deficit.segments.last?.start == nil && deficit.ownSeconds == 0)
print("History, privacy and over-budget tests passed")

// The pre-income wire format has no direction field.
var ledger = try JSONDecoder().decode(TodaySpending.self, from: JSONEncoder().encode(booked))
precondition(ledger.entries(at: now, calendar: cal).first?.isIncome == false)
let bonusID = UUID()
let sampleTime = time(24,11)
var sample = BudgetConfig(salary:17400)
sample.items = [Expense(name:"房租",amount:9300)]
func sampleEngine() -> BurnEngine {
    BurnEngine(sample, at:sampleTime, calendar:cal, spending:ledger)
}
let beforeBonus = sampleEngine()
precondition(beforeBonus.target == time(24,13,21))
ledger.add(cents:5000,note:" 奖金 ",income:true,at:sampleTime,calendar:cal,id:bonusID)
ledger = try JSONDecoder().decode(TodaySpending.self, from: JSONEncoder().encode(ledger))
let afterBonus = sampleEngine()
precondition(afterBonus.entries.last?.note == "奖金" && afterBonus.target == time(24,11,51))
check(afterBonus.net, beforeBonus.net + 50)
check(afterBonus.burned, beforeBonus.burned)
check(afterBonus.daily, 335)
check(afterBonus.remaining, 85)
check(afterBonus.segments.last!.duration, 309 * 60)
let bonusReport = DayReport(sample,sampleTime,ledger,keep:false,cal:cal)
check(bonusReport.pay,850)
check(bonusReport.extra,35)
precondition(bonusReport.details == nil && bonusReport.payoffMinute == 711)
ledger.remove(bonusID)
check(sampleEngine().net,beforeBonus.net)
precondition(sampleEngine().target == beforeBonus.target)
ledger.add(cents:33500,note:"",income:true,at:sampleTime,calendar:cal)
let coveredByIncome = sampleEngine()
precondition(coveredByIncome.covered && coveredByIncome.target == nil && coveredByIncome.progress == 1)
check(coveredByIncome.ownSeconds,coveredByIncome.workedSeconds)
ledger.add(cents:10000,note:"",income:true,at:sampleTime,calendar:cal)
check(DayReport(sample,sampleTime,ledger,keep:true,cal:cal).personal,28800)
precondition(BurnEngine(sample,at:time(25,11),calendar:cal,spending:ledger).entries.isEmpty)
sample.restDay = sampleTime
let restIncome = sampleEngine()
precondition(!restIncome.workingDay && restIncome.target == nil)
check(restIncome.earned,435)
check(restIncome.ownSeconds,0)
print("Income, expense, payoff, undo and rollover tests passed")


// Timeline: manual expenses group by name; the breakdown keeps every entry; income is not a segment.
var timelineBook = TodaySpending()
let timelineTime = time(24,15)
var timelinePlan = BudgetConfig(salary:17400)
timelinePlan.items = [Expense(name:"房租",amount:9300)]
timelineBook.add(cents:2000,note:"停车",at:timelineTime,calendar:cal)
timelineBook.add(cents:2500,note:"咖啡",at:timelineTime,calendar:cal)
timelineBook.add(cents:3000,note:" 停车 ",at:timelineTime,calendar:cal)
timelineBook.add(cents:5000,note:"奖金",income:true,at:timelineTime,calendar:cal)
let timeline = BurnEngine(timelinePlan,at:timelineTime,calendar:cal,spending:timelineBook)
precondition(timeline.segments.map(\.name) == ["房租","停车","咖啡","自己"], "\(timeline.segments.map(\.name))")
precondition(!timeline.segments.contains { $0.name == "今日手记" || $0.name == "奖金" })
check(timeline.segments[1].duration, 50 / timeline.wage)
check(timeline.segments[2].duration, 25 / timeline.wage)
precondition(timeline.entries.count == 4)
precondition(timeline.entries.map(\.note) == ["停车","咖啡","停车","奖金"])
precondition(timeline.entries.map(\.cents) == [2000,2500,3000,5000])
precondition(timeline.entries.last?.isIncome == true)
var noBonusBook = TodaySpending()
noBonusBook.add(cents:2000,note:"停车",at:timelineTime,calendar:cal)
noBonusBook.add(cents:2500,note:"咖啡",at:timelineTime,calendar:cal)
noBonusBook.add(cents:3000,note:"停车",at:timelineTime,calendar:cal)
let noBonus = BurnEngine(timelinePlan,at:timelineTime,calendar:cal,spending:noBonusBook)
precondition(timeline.target! < noBonus.target!)
check(timeline.net, noBonus.net + 50)
check(timeline.ownSeconds, noBonus.ownSeconds + 50 / timeline.wage)
precondition(timeline.segments.map(\.name) == noBonus.segments.map(\.name))
var blankBook = TodaySpending()
blankBook.add(cents:1000,note:"",at:timelineTime,calendar:cal)
blankBook.add(cents:1500,note:"   ",at:timelineTime,calendar:cal)
let blank = BurnEngine(timelinePlan,at:timelineTime,calendar:cal,spending:blankBook)
precondition(blank.segments.map(\.name) == ["房租","支出","自己"], "\(blank.segments.map(\.name))")
check(blank.segments[1].duration, 25 / blank.wage)
timelinePlan.hidden = true
let privateTimeline = BurnEngine(timelinePlan,at:timelineTime,calendar:cal,spending:timelineBook)
precondition(privateTimeline.segments.map(\.name) == ["固定开支","临时支出","临时支出","自己"], "\(privateTimeline.segments.map(\.name))")
precondition(!privateTimeline.segments.contains { ["停车","咖啡","奖金","今日手记"].contains($0.name) })
timelinePlan.hidden = false
print("Timeline grouping tests passed")

// Profit-loss calendar: DayReport net/covered/payoffText/timeline + legacy decode backward compatibility
var calPlan = BudgetConfig()
calPlan.salary = 17400
calPlan.days = 21.75 // 800/day, 100/hr
calPlan.items = [Expense(name:"房租", amount:9300)] // 300/day in March (31 days) -> 3hr
calPlan.ready = true
var profitBook = TodaySpending()
profitBook.add(cents:2000, note:"停车", at:timelineTime, calendar:cal)
profitBook.add(cents:3000, note:"停车", at:timelineTime, calendar:cal)
profitBook.add(cents:2500, note:"咖啡", at:timelineTime, calendar:cal)
profitBook.add(cents:5000, note:"奖金", income:true, at:timelineTime, calendar:cal)
let profitDay = DayReport(calPlan, timelineTime, profitBook, keep:true, cal:cal)
precondition(profitDay.covered)
check(profitDay.net, 850 - 375) // 475
precondition(profitDay.payoffText == "13:15 回本", profitDay.payoffText)
precondition(profitDay.timeline?.map(\.name) == ["房租","停车","咖啡","自己"], "\(profitDay.timeline ?? [])")
precondition(profitDay.details?.count == 4)

let maskedDay = DayReport(calPlan, timelineTime, profitBook, keep:false, cal:cal)
precondition(maskedDay.details == nil)
precondition(maskedDay.timeline?.map(\.name) == ["房租","临时支出","自己"], "\(maskedDay.timeline ?? [])")

var lossBook = TodaySpending()
lossBook.add(cents:60000, note:"大餐", at:timelineTime, calendar:cal)
let lossDay = DayReport(calPlan, timelineTime, lossBook, keep:true, cal:cal)
precondition(!lossDay.covered)
check(lossDay.net, 800 - 900) // -100
precondition(lossDay.payoffText == "当日未回本", lossDay.payoffText)

// Legacy DayReport JSON without "timeline" field must decode cleanly and reconstruct timeline
let legacyJSON = #"""
{"id":"2026-03-25","day":796089600,"pay":800,"fixed":300,"extra":75,"personal":15300,"work":true,"payoffMinute":825,"details":[{"id":"00000000-0000-0000-0000-000000000001","cents":5000,"note":"停车"},{"id":"00000000-0000-0000-0000-000000000002","cents":2500,"note":"咖啡"}]}
"""#.data(using: .utf8)!
let legacyDay = try JSONDecoder().decode(DayReport.self, from: legacyJSON)
precondition(legacyDay.timeline == nil)
precondition(legacyDay.covered)
check(legacyDay.net, 425)
precondition(legacyDay.payoffText == "13:45 回本", legacyDay.payoffText)
let reconstructed = legacyDay.resolvedTimeline(using: calPlan, cal: cal)
precondition(reconstructed.map(\.name) == ["房租","停车","咖啡","自己"], "\(reconstructed)")
print("Profit-loss calendar & backward-compat tests passed")

// MARK: - CloudKit Sync & Silent Failure Tests

// 1. Settings LWW merge (preserving local privacy hidden flag)
do {
    var localBudget = BudgetConfig()
    localBudget.salary = 15000
    localBudget.items = [Expense(name: "房租", amount: 5000)]
    localBudget.ready = true
    localBudget.hidden = true

    var remoteBudget = BudgetConfig()
    remoteBudget.salary = 20000
    remoteBudget.items = [Expense(name: "房租", amount: 6000), Expense(name: "吃饭", amount: 2000)]
    remoteBudget.ready = true
    remoteBudget.hidden = false

    let t1 = Date(timeIntervalSince1970: 1_700_000_000)
    let t2 = Date(timeIntervalSince1970: 1_700_003_600)

    let local = SyncedSettings(budget: localBudget, archive: true, keepDetails: false, updatedAt: t1)
    let remoteNewer = SyncedSettings(budget: remoteBudget, archive: true, keepDetails: true, updatedAt: t2)
    let res1 = CloudSyncMerger.mergeSettings(local: local, remote: remoteNewer)
    precondition(res1.localChanged && !res1.shouldPush)
    precondition(res1.merged.budget.salary == 20000)
    precondition(res1.merged.budget.hidden == true, "Must preserve local hidden flag")
    precondition(res1.merged.keepDetails == true)

    let localNewer = SyncedSettings(budget: localBudget, archive: true, keepDetails: false, updatedAt: t2)
    let remoteOlder = SyncedSettings(budget: remoteBudget, archive: false, keepDetails: true, updatedAt: t1)
    let res2 = CloudSyncMerger.mergeSettings(local: localNewer, remote: remoteOlder)
    precondition(!res2.localChanged && res2.shouldPush)
    precondition(res2.merged.budget.salary == 15000)

    var unreadyLocal = local
    unreadyLocal.budget.ready = false
    let res3 = CloudSyncMerger.mergeSettings(local: unreadyLocal, remote: remoteOlder)
    precondition(res3.localChanged && !res3.shouldPush && res3.merged.budget.ready)
}

// 2. Today's ledger CRDT merge (union + tombstones + income flag + dayKey guard)
do {
    let idMac = UUID()
    let idIOS = UUID()
    let idDeleted = UUID()
    let t1 = Date(timeIntervalSince1970: 1_700_000_100)
    let t2 = Date(timeIntervalSince1970: 1_700_000_200)

    let pMac = TodaySpending.Purchase(id: idMac, cents: 2500, note: "咖啡", income: nil)
    let pIOS = TodaySpending.Purchase(id: idIOS, cents: 5000, note: "奖金", income: true)
    let pDel = TodaySpending.Purchase(id: idDeleted, cents: 1800, note: "奶茶", income: nil)

    let remote = SyncedLedger(
        dayKey: "2026-12-29",
        purchases: [pIOS, pDel],
        deletedIDs: [],
        updatedAt: t2
    )
    let merged = CloudSyncMerger.mergeLedger(
        dayKey: "2026-12-29",
        localEntries: [pMac],
        localDeleted: [idDeleted],
        localUpdatedAt: t1,
        remote: remote
    )
    precondition(merged.localChanged && merged.shouldPush)
    precondition(merged.entries.map { $0.id } == [idMac, idIOS], "Deleted item must not resurrect")
    precondition(merged.entries[1].isIncome)
    precondition(merged.deletedIDs.contains(idDeleted))

    // Stale remote dayKey must be ignored
    let staleRemote = SyncedLedger(dayKey: "2026-12-28", purchases: [pIOS], deletedIDs: [], updatedAt: t2)
    let staleRes = CloudSyncMerger.mergeLedger(
        dayKey: "2026-12-29",
        localEntries: [pMac],
        localDeleted: [],
        localUpdatedAt: t1,
        remote: staleRemote
    )
    precondition(!staleRes.localChanged && staleRes.shouldPush)
    precondition(staleRes.entries.map { $0.id } == [idMac])
}

// 3. History merge (cross-device DayReport union, timestamps, timeline preserved)
do {
    let d1 = time(24, 18)
    let d2 = time(25, 18)
    var b1 = TodaySpending(); b1.add(cents: 3000, note: "午餐", at: d1, calendar: cal)
    var b2 = TodaySpending(); b2.add(cents: 2000, note: "停车", at: d2, calendar: cal)
    let r1 = DayReport(calPlan, d1, b1, keep: true, cal: cal)
    let r2 = DayReport(calPlan, d2, b2, keep: true, cal: cal)

    let t1 = Date(timeIntervalSince1970: 1_700_001_000)
    let t2 = Date(timeIntervalSince1970: 1_700_002_000)

    let res = CloudSyncMerger.mergeHistory(
        local: [r1],
        localTimestamps: [r1.id: t1],
        remote: [r2.id: SyncedDayHistory(report: r2, updatedAt: t2)]
    )
    precondition(res.localChanged)
    precondition(res.merged.map { $0.id } == [r1.id, r2.id])
    precondition(res.merged[1].timeline == r2.timeline)
    precondition(res.toPush.map { $0.report.id } == [r1.id])
}

// 4. CloudSyncCoordinator silent failure tests (quotaExceeded, unauthenticated, network)
final class MockCloudTransport: CloudSyncTransport, @unchecked Sendable {
    var available = true
    var fetchResult: Result<CloudSyncSnapshot, Error> = .success(CloudSyncSnapshot())
    var pushError: Error? = nil
    var pushCount = 0
    var lastPushedSettings: SyncedSettings?
    var lastPushedLedger: SyncedLedger?
    var lastPushedHistory: [SyncedDayHistory] = []

    func isAccountAvailable() async -> Bool { available }
    func fetchAll(todayKey: String) async throws -> CloudSyncSnapshot {
        try fetchResult.get()
    }
    func push(settings: SyncedSettings?, ledger: SyncedLedger?, history: [SyncedDayHistory]) async throws {
        pushCount += 1
        lastPushedSettings = settings
        lastPushedLedger = ledger
        lastPushedHistory = history
        if let pushError { throw pushError }
    }
}

let syncDone = DispatchSemaphore(value: 0)
Task {
    let t0 = Date(timeIntervalSince1970: 1_700_010_000)
    var b = calPlan
    b.hidden = true
    let localSettings = SyncedSettings(budget: b, archive: true, keepDetails: true, updatedAt: t0)
    let p = TodaySpending.Purchase(id: UUID(), cents: 1500, note: "地铁", income: nil)

    // 4a. Normal push sanitizes hidden=false
    let okTransport = MockCloudTransport()
    let okCoord = CloudSyncCoordinator(transport: okTransport, now: { t0 })
    let okRes = await okCoord.reconcile(
        localSettings: localSettings,
        todayKey: "2026-12-29",
        localEntries: [p],
        localDeleted: [],
        localLedgerUpdatedAt: t0,
        localHistory: [profitDay],
        localHistoryTimestamps: [profitDay.id: t0]
    )
    precondition(okRes != nil)
    precondition(okTransport.pushCount == 1)
    precondition(okTransport.lastPushedSettings?.budget.hidden == false, "hidden must not leak to cloud")
    precondition(okTransport.lastPushedLedger?.purchases == [p])
    precondition(okTransport.lastPushedHistory.count == 1)

    // 4b. quotaExceeded on push -> silent failure + cooldown skips subsequent pushes, remote read still applied
    let quotaTransport = MockCloudTransport()
    var remoteB = calPlan
    remoteB.salary = 22000
    let remoteSnap = CloudSyncSnapshot(
        settings: SyncedSettings(budget: remoteB, archive: true, keepDetails: true, updatedAt: t0.addingTimeInterval(60)),
        ledger: nil,
        history: [:]
    )
    quotaTransport.fetchResult = .success(remoteSnap)
    quotaTransport.pushError = CloudSyncFailure(.quotaExceeded)

    let quotaCoord = CloudSyncCoordinator(transport: quotaTransport, quotaCooldown: 1800, now: { t0 })
    let qRes = await quotaCoord.reconcile(
        localSettings: localSettings,
        todayKey: "2026-12-29",
        localEntries: [p],
        localDeleted: [],
        localLedgerUpdatedAt: t0,
        localHistory: [profitDay],
        localHistoryTimestamps: [profitDay.id: t0]
    )
    precondition(qRes != nil, "Should still return merged remote settings even if push hit quotaExceeded")
    precondition(qRes!.settings.merged.budget.salary == 22000)
    precondition(quotaTransport.pushCount == 1)
    let inCooldown = await quotaCoord.isInQuotaCooldown
    precondition(inCooldown == true)

    // Subsequent push during cooldown must silently no-op
    await quotaCoord.pushOnly(settings: localSettings, ledger: nil, history: [SyncedDayHistory(report: profitDay, updatedAt: t0)])
    precondition(quotaTransport.pushCount == 1, "Cooldown must suppress further pushes silently")

    // 4c. Unauthenticated -> silent nil, zero network calls
    let unauthTransport = MockCloudTransport()
    unauthTransport.available = false
    let unauthCoord = CloudSyncCoordinator(transport: unauthTransport, now: { t0 })
    let uRes = await unauthCoord.reconcile(
        localSettings: localSettings,
        todayKey: "2026-12-29",
        localEntries: [p],
        localDeleted: [],
        localLedgerUpdatedAt: t0,
        localHistory: [],
        localHistoryTimestamps: [:]
    )
    precondition(uRes == nil && unauthTransport.pushCount == 0)

    // 4d. Network failure on fetch -> silent nil, no crash
    let netTransport = MockCloudTransport()
    netTransport.fetchResult = .failure(CloudSyncFailure(.network))
    let netCoord = CloudSyncCoordinator(transport: netTransport, now: { t0 })
    let nRes = await netCoord.reconcile(
        localSettings: localSettings,
        todayKey: "2026-12-29",
        localEntries: [p],
        localDeleted: [],
        localLedgerUpdatedAt: t0,
        localHistory: [],
        localHistoryTimestamps: [:]
    )
    precondition(nRes == nil && netTransport.pushCount == 0)

    syncDone.signal()
}
syncDone.wait()
print("CloudKit sync & silent failure tests passed")

// MARK: - Capsule banner copy & node dedupe
do {
    let voices: [String?] = [nil, "毒舌", "温柔", "极简"]
    for voice in voices {
        for moment in CapsuleMoment.allCases {
            for covered in [false, true] {
                let text = CapsuleCopy.node(moment, voice: voice, covered: covered)
                if voice == "极简" {
                    precondition(text == nil, "极简节点应静默")
                } else {
                    precondition(text != nil && !text!.isEmpty, "节点文案不能为空")
                    precondition(text!.count <= CapsuleCopy.maxLength, "节点文案过长: \(text!)")
                    precondition(!text!.contains("¥"), "节点文案不应带金额")
                }
            }
        }
        for income in [false, true] {
            for privacy in [false, true] {
                for wasted: Double? in [nil, 20, 90, 12 * 60, 75 * 60, 130 * 60] {
                    let text = CapsuleCopy.record(income: income, wastedSeconds: wasted, voice: voice, privacy: privacy)
                    if voice == "极简" {
                        precondition(text == nil, "极简记一笔应静默")
                    } else {
                        precondition(text != nil && !text!.isEmpty, "记一笔文案不能为空")
                        precondition(text!.count <= CapsuleCopy.maxLength, "记一笔文案过长: \(text!)")
                        precondition(!text!.contains("¥"), "记一笔文案不应带金额")
                    }
                }
            }
        }
    }
    let sharpExpense = CapsuleCopy.record(income: false, wastedSeconds: 12 * 60, voice: "毒舌", privacy: false)!
    precondition(sharpExpense == "又白干了 12 分钟", sharpExpense)
    let sharpPrivate = CapsuleCopy.record(income: false, wastedSeconds: 12 * 60, voice: nil, privacy: true)!
    precondition(sharpPrivate == "又白干了 12 分钟", sharpPrivate)
    precondition(!sharpPrivate.contains("¥"))
    let gentleExpense = CapsuleCopy.record(income: false, wastedSeconds: 12 * 60, voice: "温柔", privacy: true)!
    precondition(gentleExpense == "记下了，慢慢来就好", gentleExpense)
    let sharpIncome = CapsuleCopy.record(income: true, wastedSeconds: nil, voice: "毒舌", privacy: false)!
    precondition(sharpIncome == "意外之财，回本提前了", sharpIncome)
    let gentleIncome = CapsuleCopy.record(income: true, wastedSeconds: nil, voice: "温柔", privacy: false)!
    precondition(gentleIncome == "这笔收入，让今天轻松点", gentleIncome)
    precondition(CapsuleCopy.node(.lunch, voice: "毒舌", covered: false) == "工资午休中，生活费没休息")
    precondition(CapsuleCopy.node(.lunch, voice: "温柔", covered: false) == "慢慢吃，好好休息")
    precondition(CapsuleCopy.displaySeconds >= 5 && CapsuleCopy.displaySeconds <= 6)

    // 同一天按顺序经过各节点，每个只触发一次
    var gate = CapsuleBannerGate()
    let day = "2026-12-29"
    precondition(gate.observe(day: day, stage: .before, covered: false, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .working, covered: false, workingDay: true) == .startWork)
    precondition(gate.observe(day: day, stage: .working, covered: false, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .lunch, covered: false, workingDay: true) == .lunch)
    precondition(gate.observe(day: day, stage: .lunch, covered: false, workingDay: true) == nil)
    // 午休结束后回到工作中，不应再弹「开工」
    precondition(gate.observe(day: day, stage: .working, covered: false, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .working, covered: true, workingDay: true) == .covered)
    precondition(gate.observe(day: day, stage: .working, covered: true, workingDay: true) == nil)
    // 回本后又跌回未回本，再回本也不重复
    precondition(gate.observe(day: day, stage: .working, covered: false, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .working, covered: true, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .lastHour, covered: true, workingDay: true) == .lastHour)
    precondition(gate.observe(day: day, stage: .lastHour, covered: true, workingDay: true) == nil)
    precondition(gate.observe(day: day, stage: .after, covered: true, workingDay: true) == .offWork)
    precondition(gate.observe(day: day, stage: .after, covered: true, workingDay: true) == nil)

    // 跨天重置
    let next = "2026-12-30"
    precondition(gate.observe(day: next, stage: .working, covered: false, workingDay: true) == .startWork)
    precondition(gate.observe(day: next, stage: .lunch, covered: false, workingDay: true) == .lunch)

    // 上班后首次启动落在午休：只弹午休，之后回到工作中不补弹开工
    var late = CapsuleBannerGate()
    precondition(late.observe(day: day, stage: .lunch, covered: false, workingDay: true) == .lunch)
    precondition(late.observe(day: day, stage: .working, covered: false, workingDay: true) == nil)

    // 启动时已经回本：没有 false -> true，不补弹回本
    var already = CapsuleBannerGate()
    precondition(already.observe(day: day, stage: .working, covered: true, workingDay: true) == .startWork)
    precondition(already.observe(day: day, stage: .working, covered: true, workingDay: true) == nil)

    // 休息日不触发时间节点
    var off = CapsuleBannerGate()
    precondition(off.observe(day: day, stage: .weekend, covered: false, workingDay: false) == nil)
    precondition(off.observe(day: day, stage: .rest, covered: true, workingDay: false) == nil)

    // 持久化后同日不重复
    let suite = "capsule.banner.tests"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    var persisted = CapsuleBannerGate()
    precondition(persisted.observe(day: day, stage: .working, covered: false, workingDay: true) == .startWork)
    persisted.save(defaults)
    var reloaded = CapsuleBannerGate.load(defaults)
    precondition(reloaded.observe(day: day, stage: .working, covered: false, workingDay: true) == nil)
    defaults.removePersistentDomain(forName: suite)
}
print("Capsule banner tests passed")

// 9. CloudKit recordName interpolation regression tests
do {
    precondition(CloudKitTransport.settingsRecordName == "settings")
    let l1 = CloudKitTransport.ledgerRecordName(dayKey: "2026-12-29")
    let l2 = CloudKitTransport.ledgerRecordName(dayKey: "2026-12-30")
    precondition(l1 == "ledger.2026-12-29", "ledger recordName mismatch: \(l1)")
    precondition(l2 == "ledger.2026-12-30", "ledger recordName mismatch: \(l2)")
    precondition(l1 != l2, "different days must not share ledger recordName")

    let h1 = CloudKitTransport.historyRecordName(dayKey: "2026-12-29")
    let h2 = CloudKitTransport.historyRecordName(dayKey: "2026-12-30")
    precondition(h1 == "day.2026-12-29", "history recordName mismatch: \(h1)")
    precondition(h2 == "day.2026-12-30", "history recordName mismatch: \(h2)")
    precondition(h1 != h2, "different days must not share history recordName")
}
print("CloudKit recordName tests passed")
