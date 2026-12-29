import SwiftUI
import UniformTypeIdentifiers

struct ShareCard: View {
    let e: BurnEngine
    let show: Bool
    let anonymous: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(e.stage == .after ? "下班结算 · 又白干嘞" : "又白干嘞").font(.headline)
                Spacer()
                Text(e.date, format: .dateTime.month().day().hour().minute()).font(.caption)
            }
            if !e.workingDay {
                Text("今天休息").font(.title.bold())
                if show && e.income > 0 { Text("手记收入 " + money(e.income, false)) }
                if show { Text("全天成本 " + money(e.daily, false)) }
            } else if e.stage == .after {
                Text(show ? "预计结余 " + money(e.surplus, false) : e.surplus >= 0 ? "今天没白干" : "今天辛苦了").font(
                    .title.bold())
                Text("有效工作 " + labor(e.workSeconds) + " · 为自己 " + labor(e.ownSeconds))
                Text(e.payoff).foregroundStyle(gold)
                if show {
                    Text("已赚 " + money(e.earned, false) + " · 固定 " + money(e.fixedDaily, false))
                    Text("临时消费 " + money(e.recorded, false))
                }
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(show ? e.netText : e.netLabel)
                            .font(.system(size: 36, weight: .heavy, design: .rounded)).foregroundStyle(e.netColor)
                        Text(e.daily == 0 ? e.payoff : e.payoff + "   ·   " + e.coverage).font(.subheadline.bold())
                    }
                    Spacer()
                    Flame(rate: e.rate).frame(width: 45, height: 58)
                }
                Race(e: e)
                Text(String(format: "每月为固定开支打工 %.2f 天", e.survivalDays)).font(.headline)
                Text(show ? speed(e.rate, false) : (e.rate > 0.003 ? "烈火模式" : "文火模式")).foregroundStyle(gold).font(
                    .caption)
                if e.recorded > 0 {
                    Text(show ? "手记支出 " + money(e.recorded, false) : "今日已烧含手记消费")
                        .font(.caption).foregroundStyle(gold)
                }
            }
            let sorted = e.config.items.sorted { $0.amount > $1.amount }
            ForEach(sorted.prefix(4)) { item in
                HStack {
                    Text(anonymous ? "固定开支" : item.name).frame(width: 74, alignment: .leading)
                    Bar(fraction: e.share(item)).frame(height: 6)
                    Text(e.share(item), format: .percent.precision(.fractionLength(0))).frame(
                        width: 42, alignment: .trailing)
                }.font(.caption)
            }
            if sorted.count > 4 { Text("仅展示预算最高的四项").font(.caption2) }
            Spacer(minLength: 0)
            Text(e.line).font(.subheadline.bold())
            Text(notice).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(3)
        }.lineLimit(1).minimumScaleFactor(0.55).monospacedDigit().padding(26)
            .frame(width: 360, height: 480).foregroundStyle(.white)
            .background(
                RadialGradient(
                    colors: [ember.opacity(0.24), .clear], center: .topTrailing, startRadius: 0, endRadius: 280)
            )
            .background(ink).environment(\.colorScheme, .dark).environment(\.dynamicTypeSize, .medium)
    }
}
struct ShareView: View {
    var onClose: (() -> Void)? = nil
    let e: BurnEngine
    @Environment(\.dismiss) private var dismiss
    @LocalState private var reveal = false
    @LocalState private var status = ""
    @LocalState private var anonymous = true
    var card: ShareCard {
        ShareCard(e: e, show: reveal && !e.config.hidden, anonymous: anonymous || e.config.hidden)
    }
    @MainActor func render() -> CGImage? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.cgImage
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("今日战报").bold()
                Spacer()
                Button("完成") { if let onClose { onClose() } else { dismiss() } }
            }
            ScrollView {
                card.scaleEffect(0.82).frame(width: 296, height: 394).clipShape(RoundedRectangle(cornerRadius: 18))
                Toggle("显示具体金额", isOn: $reveal).disabled(e.config.hidden).fixedSize()
                Toggle("隐藏分类名称", isOn: $anonymous).disabled(e.config.hidden).fixedSize()
                Text("分享图不含手记备注").font(.caption).foregroundStyle(.secondary)
                if let cg = render() {
                    #if os(macOS)
                        let image = NSImage(cgImage: cg, size: NSSize(width: 1080, height: 1440))
                        HStack {
                            Button("复制") {
                                NSPasteboard.general.clearContents()
                                status = NSPasteboard.general.writeObjects([image]) ? "已复制" : "复制失败"
                            }
                            Button("保存 PNG") {
                                let panel = NSSavePanel()
                                panel.allowedContentTypes = [.png]
                                panel.nameFieldStringValue = "又白干嘞.png"
                                if panel.runModal() == .OK, let url = panel.url {
                                    do {
                                        guard
                                            let png = NSBitmapImageRep(cgImage: cg).representation(
                                                using: .png, properties: [:])
                                        else {
                                            status = "编码失败"
                                            return
                                        }
                                        try png.write(to: url)
                                        status = "已保存"
                                    } catch { status = error.localizedDescription }
                                }
                            }
                            ShareLink(
                                item: Image(nsImage: image),
                                preview: SharePreview("又白干嘞", image: Image(nsImage: image)))
                        }
                        Text(status).font(.caption)
                    #else
                        let image = Image(uiImage: UIImage(cgImage: cg))
                        ShareLink(item: image, preview: SharePreview("又白干嘞", image: image)) {
                            Label("分享战报", systemImage: "square.and.arrow.up")
                        }.buttonStyle(.borderedProminent).tint(ember).padding()
                    #endif
                } else {
                    Text("无法生成图片")
                }
            }
        }.padding().preferredColorScheme(.dark)
            #if os(macOS)
                .frame(width: 390, height: 590)
            #endif
    }
}
