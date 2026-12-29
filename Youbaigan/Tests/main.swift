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
