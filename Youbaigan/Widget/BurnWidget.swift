import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    var date: Date
    var e: BurnEngine
    init(_ c: BudgetConfig, _ time: Date, spending: TodaySpending = .init()) {
        date = time
        e = BurnEngine(c, at: time, spending: spending)
    }
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(BudgetConfig(),Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(.load(),Date(), spending: .load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let config = BudgetConfig.load()
        let spending = TodaySpending.load()
        let start = Calendar.current.dateInterval(of: .minute, for: Date())!.start
        let entries = (0..<60).map { Entry(config,start.addingTimeInterval(Double($0)*60), spending: spending) }
        completion(Timeline(entries: entries,policy: .atEnd))
    }
}
struct Tile: View {
    @Environment(\.widgetFamily) var family
    let e: BurnEngine
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading,spacing: 5) {
                HStack {
                    Flame(rate: e.rate).frame(width: 15,height: 19)
                    Text(e.config.hidden ? "隐私模式" : speed(e.rate,false)).font(.caption.bold())
                }
                if e.config.ready {
                    Text(e.summary)
                        .font(.title2.bold()).foregroundStyle(e.netColor).privacySensitive()
                    Text(e.payoff).font(.caption)
                    Race(e: e, thickness: 2)
                    Text(e.coverage + (e.recorded > 0 ? " · 含手记" : " · 估算")).font(.caption2).foregroundStyle(.secondary)
                } else { Text("又白干嘞").bold(); Text("打开 App 设置预算").font(.caption) }
            }.frame(maxWidth:.infinity,alignment:.leading)
            if family == .systemMedium && e.config.ready {
                VStack(spacing: 7) {
                    ForEach(e.config.items.sorted { $0.amount > $1.amount }.prefix(3)) { item in
                        HStack {
                            Text(item.name); Spacer()
                            Text(e.share(item), format:.percent.precision(.fractionLength(0)))
                        }.font(.caption)
                        Bar(fraction: e.share(item)).frame(height: 3)
                    }
                }.frame(maxWidth:.infinity)
            }
        }.lineLimit(1).minimumScaleFactor(0.6).monospacedDigit().foregroundStyle(.white)
        .containerBackground(for: .widget) { ink }
    }
}
@main struct BurnWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BurnWidget", provider: Provider()) { entry in Tile(e:entry.e) }
            .configurationDisplayName("又白干嘞").description("今日净额与回本进度 · 按预算估算")
            .supportedFamilies([.systemSmall,.systemMedium])
    }
}
