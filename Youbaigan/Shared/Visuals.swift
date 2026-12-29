import SwiftUI

let jade = Color(red: 52/255, green: 211/255, blue: 153/255)
let ember = Color(red: 1, green: 90/255, blue: 54/255)
let gold = Color(red: 1, green: 176/255, blue: 32/255)
let heat = LinearGradient(colors: [ember, gold], startPoint: .leading, endPoint: .trailing)
let ink = Color(red: 11/255, green: 12/255, blue: 14/255)
let notice = "按预算估算，仅供参考。"

extension BurnEngine {
    var netColor: Color {
        switch balance {
        case .negative: return ember
        case .zero: return .secondary
        case .positive: return jade
        }
    }
    var netText: String { money(net, false, signed: balance != .zero) }
    var summary: String { !workingDay && income == 0 ? "已用 " + money(burned,config.hidden) : config.hidden ? coverage : netText }
    var netLabel: String {
        switch balance {
        case .negative: return "当前净亏"
        case .zero: return "当前持平"
        case .positive: return "当前净赚"
        }
    }
}

func money(_ value: Double, _ hidden: Bool, signed: Bool = false) -> String {
    if hidden { return "¥•••.••" }
    return (value < 0 ? "−" : signed ? "+" : "") + String(format: "¥%.2f", abs(value))
}
func speed(_ value: Double, _ hidden: Bool) -> String {
    hidden ? "¥••••/秒" : String(format: "¥%.4f/秒", value)
}

struct Spark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 10, y: 0))
        p.addCurve(to: CGPoint(x: 15, y: 12), control1: CGPoint(x: 18,y: 6), control2: CGPoint(x: 12,y: 10))
        p.addQuadCurve(to: CGPoint(x: 18,y: 7), control: CGPoint(x: 18,y: 11))
        p.addCurve(to: CGPoint(x: 11,y: 27), control1: CGPoint(x: 26,y: 17),control2: CGPoint(x: 21,y: 27))
        p.addCurve(to: CGPoint(x: 3,y: 10), control1: CGPoint(x: 1,y: 27),control2: CGPoint(x: -2,y: 18))
        p.addQuadCurve(to: CGPoint(x: 5,y: 15),control: CGPoint(x: 3,y: 14))
        p.addCurve(to: CGPoint(x: 10,y: 0),control1: CGPoint(x: 4,y: 9),control2: CGPoint(x: 13,y: 6))
        return p.applying(.init(scaleX: rect.width/22, y: rect.height/27))
    }
}
struct Flame: View {
    var rate: Double
    var live = false
    var loss = false
    @Environment(\.accessibilityReduceMotion) var reduce
    @LocalState private var pulse = false
    @LocalState private var jump = false
    var body: some View {
        let t = min(1, rate / 0.006)
        let moving = live && !reduce
        ZStack(alignment: .bottom) {
            Spark().fill(LinearGradient(colors: [gold,ember], startPoint: .top,endPoint: .bottom))
            Spark().fill(.yellow).scaleEffect(0.51, anchor: .bottom)
                .rotationEffect(.degrees(moving && pulse ? -5 : 0))
        }
        .scaleEffect(y: moving ? (pulse ? 1.06 : 0.94) : 1, anchor: .bottom)
        .rotationEffect(.degrees(moving ? (pulse ? 2.5 : -2.5) : 0))
        .animation(moving ? .easeInOut(duration: 1.6 - 0.9*t).repeatForever() : nil, value: pulse)
        .scaleEffect((0.85 + 0.5*t) * (jump ? 1.25 : 1))
        .shadow(color: ember.opacity(loss ? 0.55 : 0.18), radius: 5)
        .onChange(of: moving, initial: true) { _, active in pulse = active }
        .task(id: loss) {
            guard moving && loss else { jump = false; return }
            withAnimation(.spring(response: 0.35,dampingFraction: 0.6)) { jump = true }
            try? await Task.sleep(for: .milliseconds(230))
            withAnimation(.spring()) { jump = false }
        }.accessibilityHidden(true)
    }
}
struct Bar: View {
    var fraction: Double
    var green = false
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.1)).overlay(alignment: .leading) {
                Capsule().fill(green ? AnyShapeStyle(jade) : AnyShapeStyle(heat))
                    .frame(width: g.size.width * min(1,max(0,fraction)))
            }
        }
    }
}
struct Race: View {
    let e: BurnEngine
    var thickness: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        let scale = max(e.earned,e.burned,1e-12)
        VStack(spacing: thickness * 0.75) {
            Bar(fraction: e.earned / scale, green: true).frame(height: thickness)
            Bar(fraction: e.burned / scale).frame(height: thickness)
        }.animation(reduce ? nil : .linear(duration: 1), value: e.date)
    }
}
struct EntryRow: View {
    let item: TodaySpending.Purchase
    let hidden: Bool

    var body: some View {
        HStack {
            Text(hidden ? "••••" : item.note.isEmpty ? (item.isIncome ? "收入" : "支出") : item.note)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(money(item.signedAmount, hidden, signed: true))
                .monospacedDigit().foregroundStyle(item.isIncome ? jade : gold)
                .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
        }
    }
}

struct Costs: View {
    let e: BurnEngine
    var body: some View {
        VStack(spacing: 12) {
            ForEach(e.entries.reversed()) { item in
                EntryRow(item: item, hidden: e.config.hidden)
            }
            if e.fixedDaily > 0 {
                LabeledContent("固定开支", value: speed(e.rate, e.config.hidden))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(e.config.items.filter { $0.amount > 0 }) { item in
                let ratio = e.share(item)
                VStack(spacing: 5) {
                    HStack {
                        Text(e.config.hidden ? "固定开支" : item.name).lineLimit(1)
                        Text(ratio,format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary)
                        Spacer()
                        Text(money(e.fixedBurned*ratio,e.config.hidden))
                    }.font(.caption).monospacedDigit().minimumScaleFactor(0.65)
                    Bar(fraction: ratio).frame(height: 3)
                }
            }
        }
    }
}
struct Score: View {
    let e: BurnEngine
    var body: some View {
        HStack {
            Text("已赚 " + money(e.earned,e.config.hidden)).foregroundStyle(jade)
            Spacer()
            Text("已烧 " + money(e.burned,e.config.hidden)).foregroundStyle(ember)
        }.font(.caption.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}

 // Use the property wrapper across SDK versions.
typealias LocalState<Value> = SwiftUI.State<Value>
