import Foundation
var cal = Calendar(identifier:.gregorian)
cal.timeZone = TimeZone(secondsFromGMT:0)!
var c = BudgetConfig(salary:17400,days:21.75,start:540,end:1020)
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
precondition(at(time(24,8)).loss(after:false))
precondition(!noon.loss(after:true))
precondition(at(time(24,0,1)).loss(after:true))
precondition(!at(time(24,0,1)).loss(after:false))
check(at(time(12,12,0,2,2024)).daily,3100/29)
check(at(time(1,0,0,2,2026)).daily,3100/28)
c.weekdaysOnly = false
check(at(time(26,13)).earned,400)
c.items = []
check(at(time(24,0)).progress,1)
c.items = [Expense(name:"超支",amount:31000)]
precondition(at(time(24,12)).target == nil)
c.end = c.start
precondition(!c.valid)
check(at(time(24,12)).wage,0)
print("BurnEngine tests passed")
