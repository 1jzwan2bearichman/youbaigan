import SwiftUI

@main struct PhoneApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            Group {
                if store.budget.ready { Today(store:store) }
                else { Setup(store:store) {} }
            }.preferredColorScheme(.dark).tint(gold)
        }
    }
}

struct Today: View {
    @ObservedObject var store: Store
    @LocalState private var editing = false
    @LocalState private var sharing = false
    @LocalState private var snapshot = Date()
    @LocalState private var loss = false
    @Environment(\.scenePhase) private var phase
    var body: some View {
        let c = store.budget
        TimelineView(.periodic(from:.now,by:1)) { tick in
            let e = BurnEngine(c,at:tick.date)
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    HStack(spacing:20) {
                        Text("又白干嘞").font(.title.bold())
                        Spacer()
                        Button { store.toggle() } label: {
                            Image(systemName:c.hidden ? "eye.slash" : "eye")
                        }.accessibilityLabel("切换隐私模式")
                        Button { editing = true } label: { Image(systemName:"gearshape") }.accessibilityLabel("预算设置")
                    }.foregroundStyle(.white)
                    VStack(alignment:.leading,spacing:16) {
                        HStack {
                            Flame(rate:e.rate,live:phase == .active,loss:loss).frame(width:29,height:36)
                            Text(speed(e.rate,c.hidden)).foregroundStyle(gold).bold()
                            Spacer()
                            Text("今日战况").foregroundStyle(.secondary)
                        }
                        Text(c.hidden ? "回本 " + e.percent : money(e.net,false,signed:true))
                            .font(.system(size:52,weight:.heavy,design:.rounded)).lineLimit(1).minimumScaleFactor(0.4)
                            .foregroundStyle(loss ? ember : jade)
                        Score(e:e)
                        Race(e:e,thickness:6)
                        Divider()
                        Text(e.payoff).font(.title2.bold())
                        Text(e.detail).foregroundStyle(.secondary)
                        Bar(fraction:e.progress,green:true).frame(height:3)
                    }.padding(22).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:28))
                    Text(e.line).font(.headline).foregroundStyle(gold)
                    Text("今日已烧  /  按预算估算").bold()
                    Costs(e:e)
                    Button { snapshot = tick.date; sharing = true } label: {
                        Label("生成分享图",systemImage:"square.and.arrow.up").bold().frame(maxWidth:.infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).tint(ember)
                    Text(notice).font(.caption2).foregroundStyle(.secondary)
                }.monospacedDigit().padding(22).frame(maxWidth:600)
            }.onChange(of:e.net,initial:true) { _,_ in loss = e.loss(after:loss) }
        }
        .background(RadialGradient(colors:[ember.opacity(0.19),.clear],center:.topLeading,startRadius:0,endRadius:450).background(ink).ignoresSafeArea())
        .sheet(isPresented:$editing) { Setup(store:store) { editing = false } }
        .sheet(isPresented:$sharing) { ShareView(e:BurnEngine(c,at:snapshot)) }
    }
}
