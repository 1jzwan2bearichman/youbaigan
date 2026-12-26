import SwiftUI
#if os(iOS)
import WidgetKit
#endif

@MainActor final class Store: ObservableObject {
    @Published private(set) var budget = BudgetConfig.load()
    func commit(_ value: BudgetConfig) {
        guard value.valid else { return }
        budget = value
        budget.ready = true
        budget.save()
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
    func toggle() {
        var updated = budget
        updated.hidden.toggle()
        commit(updated)
    }
}

struct AmountField: View {
    var label: String
    @Binding var value: Double
    @LocalState private var raw = ""
    var body: some View {
        TextField(label,text:$raw)
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .multilineTextAlignment(.trailing).monospacedDigit()
            .onAppear { if value > 0 && raw.isEmpty { raw = value.formatted(.number.grouping(.never).precision(.fractionLength(0...6))) } }
            .onChange(of: raw) { _, text in
                let cleaned = text.replacingOccurrences(of: ",",with: ".")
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
    init(store: Store, done: @escaping () -> Void) {
        self.store = store
        self.done = done
        _c = State(initialValue:store.budget)
    }
    func clock(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(get: {
            Calendar.current.date(from: DateComponents(hour: minutes.wrappedValue/60,minute: minutes.wrappedValue%60))!
        }, set: { time in
            minutes.wrappedValue = Calendar.current.component(.hour,from:time)*60 + Calendar.current.component(.minute,from:time)
        })
    }
    var body: some View {
        let e = BurnEngine(c,at:Date())
        VStack(alignment:.leading,spacing: 15) {
            HStack {
                Text("又白干嘞   /   0\(step+1)   —   03").font(.caption.bold()).foregroundStyle(gold)
                Spacer()
                if store.budget.ready { Button("取消",action:done) }
            }
            Text(["你的一秒值多少？","每月生活成本","生存报告"][step]).font(.largeTitle.bold())
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if step == 0 {
                        HStack { Text("税后月薪 ¥"); AmountField(label:"月薪",value:$c.salary) }
                        HStack { Text("每月计薪天数"); AmountField(label:"天数",value:$c.days) }
                        DatePicker("上班",selection:clock($c.start),displayedComponents:.hourAndMinute)
                        DatePicker("下班",selection:clock($c.end),displayedComponents:.hourAndMinute)
                        Toggle("扣除午休", isOn: $c.lunchEnabled)
                        if c.lunchEnabled {
                            DatePicker("午休开始", selection: clock($c.lunchStart), displayedComponents: .hourAndMinute)
                            DatePicker("午休结束", selection: clock($c.lunchEnd), displayedComponents: .hourAndMinute)
                        }
                        Toggle("今天休息", isOn: Binding(
                            get: { e.stage == .rest },
                            set: { c.restDay = $0 ? Date() : nil }
                        ))
                        Toggle("周六、周日不计薪",isOn:$c.weekdaysOnly)
                        Text("计薪天数 1–31 天。下班须晚于上班。午休只扣除与班次重叠的时间。").font(.caption).foregroundStyle(.secondary)
                        if !c.validSchedule {
                            Text("请检查起止时间，扣除午休后须有有效工时。").font(.caption).foregroundStyle(ember)
                        }
                    } else if step == 1 {
                        ForEach($c.items) { $item in
                            HStack {
                                TextField("分类",text:$item.name)
                                Text("¥").foregroundStyle(.secondary)
                                AmountField(label:"0",value:$item.amount)
                                Button { c.items.removeAll { $0.id == item.id } } label: {
                                    Image(systemName:"minus.circle").foregroundStyle(ember)
                                }.buttonStyle(.plain).accessibilityLabel("删除分类")
                            }
                        }
                        Button("＋ 添加分类") { c.items.append(Expense(name:"")) }
                        Text(c.valid ? "每月合计   " + money(c.cost,false) : "请填写分类名和非负预算，总额不超过十亿元。").bold()
                    } else {
                        Text("每月为生活成本打工").foregroundStyle(.secondary)
                        Text(String(format:"%.2f 天",e.survivalDays)).font(.system(size:48,weight:.heavy,design:.rounded)).foregroundStyle(ember)
                        if e.survivalDays > c.days { Text("整月工资也盖不住预算。") }
                        if let top = c.items.max(by: { $0.amount < $1.amount }), top.amount > 0 {
                            Text("打工最久的一笔是「\(top.name)」，占预算 \(Int((e.share(top)*100).rounded()))%。")
                        }
                        Divider()
                        Text("每天烧掉 " + money(e.daily,c.hidden))
                        Text(speed(e.rate,c.hidden) + "   ·   " + e.payoff).foregroundStyle(gold)
                        Button("生成首张分享图") { sharing = true }
                    }
                    Text(notice).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }.padding(.vertical,6)
            }
            HStack {
                if step > 0 { Button("上一步") { step -= 1 } }
                Spacer()
                Button(step == 2 ? (c.ready ? "保存设置" : "开始烧吧") : "下一步") {
                    if step == 2 { store.commit(c); done() } else { step += 1 }
                }.buttonStyle(.borderedProminent).tint(ember).controlSize(.large)
                    .disabled(step == 0 ? !c.validPay : !c.valid)
            }
        }.padding(24).background(ink).preferredColorScheme(.dark)
        .sheet(isPresented:$sharing) { ShareView(e:e) }
    }
}
