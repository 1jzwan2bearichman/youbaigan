import ActivityKit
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
    func placeholder(in context: Context) -> Entry { Entry(BudgetConfig(), Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(.load(), Date(), spending: .load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let config = BudgetConfig.load()
        let spending = TodaySpending.load()
        let start = Calendar.current.dateInterval(of: .minute, for: Date())!.start
        let cal = Calendar.current
        var times = Set((0..<144).map { start.addingTimeInterval(Double($0) * 300) })
        for i in 0...1 {
            let day = cal.date(byAdding: .day, value: i, to: start)!
            let e = BurnEngine(config, at: day, spending: spending)
            for time in [cal.startOfDay(for: day), e.shiftStart, e.pauseStart, e.pauseEnd, e.shiftEnd, e.target]
                .compactMap({ $0 }) where time >= start && time <= start.addingTimeInterval(43200)
            { times.insert(time) }
        }
        let entries = times.sorted().map { Entry(config, $0, spending: spending) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}
struct Tile: View {
    @Environment(\.widgetFamily) var family
    let e: BurnEngine
    var body: some View {
        Group {
            if family == .accessoryCircular {
                Gauge(value: e.progress) {
                    Image(systemName: "flame.fill")
                } currentValueLabel: {
                    Text(e.workingDay ? e.percent : "休")
                }.gaugeStyle(.accessoryCircular)
            } else if family == .accessoryInline {
                Text(e.config.ready ? e.payoff : "打开又白干嘞")
            } else if family == .accessoryRectangular {
                VStack(alignment: .leading) {
                    Text(e.config.ready ? e.payoff : "打开 App 设置预算").bold()
                    Text(e.coverage)
                    ProgressView(value: e.progress)
                }
            } else {
                dashboard
            }
        }.containerBackground(for: .widget) {
            switch e.config.theme {
            case "松林":
                LinearGradient(
                    colors: [jade.opacity(0.38), ink], startPoint: .topLeading, endPoint: .bottomTrailing
                ).background(ink)
            case "晚霞":
                LinearGradient(
                    colors: [ember.opacity(0.45), ink], startPoint: .topLeading, endPoint: .bottomTrailing
                ).background(ink)
            default: ink
            }
        }
    }
    var dashboard: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Flame(rate: e.rate).frame(width: 15, height: 19)
                    Text(e.config.hidden ? "隐私模式" : speed(e.rate, false)).font(.caption.bold())
                }
                if e.config.ready {
                    Text(e.summary)
                        .font(.title2.bold()).foregroundStyle(e.netColor).privacySensitive()
                    Text(e.payoff).font(.caption)
                    Race(e: e, thickness: 2)
                    Text(e.coverage + (!e.entries.isEmpty ? " · 含手记" : " · 估算")).font(.caption2).foregroundStyle(
                        .secondary)
                } else {
                    Text("又白干嘞").bold()
                    Text("打开 App 设置预算").font(.caption)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if family == .systemMedium && e.config.ready {
                VStack(spacing: 7) {
                    ForEach(e.config.items.sorted { $0.amount > $1.amount }.prefix(3)) { item in
                        HStack {
                            Text(e.config.hidden ? "固定开支" : item.name)
                            Spacer()
                            Text(e.share(item), format: .percent.precision(.fractionLength(0)))
                        }.font(.caption)
                        Bar(fraction: e.share(item)).frame(height: 3)
                    }
                }.frame(maxWidth: .infinity)
            }
        }.lineLimit(1).minimumScaleFactor(0.6).monospacedDigit().foregroundStyle(.white)

    }
}
struct BurnWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BurnWidget", provider: Provider()) { entry in Tile(e: entry.e) }
            .configurationDisplayName("又白干嘞").description("今日净额与回本进度 · 按预算估算")
            .supportedFamilies([
                .systemSmall, .systemMedium, .accessoryCircular, .accessoryInline, .accessoryRectangular,
            ])
    }
}

struct CountdownActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PayoffAttributes.self) { context in
            HStack {
                Label(context.isStale ? "回本时间已到 · 打开核对" : context.state.label, systemImage: "flame.fill")
                    .foregroundStyle(gold)
                Spacer()
                if !context.isStale { TimerLabel(target: context.state.target) }
            }.padding().activityBackgroundTint(ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "flame.fill").foregroundStyle(ember) }
                DynamicIslandExpandedRegion(.center) { Text(context.isStale ? "请打开应用更新" : context.state.label) }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale { TimerLabel(target: context.state.target) }
                }
            } compactLeading: {
                Image(systemName: "flame.fill").foregroundStyle(ember)
            } compactTrailing: {
                if context.isStale {
                    Text("已到").font(.caption2).foregroundStyle(gold)
                } else {
                    TimerLabel(target: context.state.target).frame(width: 66)
                }
            } minimal: {
                Image(systemName: "flame.fill").foregroundStyle(gold)
            }
        }
    }
}
struct TimerLabel: View {
    let target: Date
    var body: some View {
        let now = Date()
        Text(timerInterval: min(now, target)...target, countsDown: true).monospacedDigit().foregroundStyle(jade)
    }
}
@main struct Widgets: WidgetBundle {
    var body: some Widget {
        BurnWidget()
        CountdownActivity()
    }
}
