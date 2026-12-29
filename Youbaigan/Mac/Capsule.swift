import SwiftUI

struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
struct Handle: NSViewRepresentable {
    var controller: Desktop
    class DragView: NSView {
        weak var controller: Desktop?
        var start = NSPoint.zero
        var origin = NSPoint.zero
        var dragged = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            NSApp.activate()
            window?.makeKeyAndOrderFront(nil)
            start = NSEvent.mouseLocation
            origin = window?.frame.origin ?? .zero
            dragged = false
        }
        override func mouseDragged(with event: NSEvent) {
            let p = NSEvent.mouseLocation
            if hypot(p.x - start.x, p.y - start.y) > 3 { dragged = true }
            if dragged {
                window?.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
            }
        }
        override func mouseUp(with event: NSEvent) {
            if dragged { controller?.finishDrag() } else { controller?.toggle() }
        }
        override func scrollWheel(with event: NSEvent) { controller?.wheel(event.scrollingDeltaY) }
        override func rightMouseDown(with event: NSEvent) { controller?.privacy() }
    }
    func makeNSView(context: Context) -> DragView {
        let v = DragView()
        v.controller = controller
        return v
    }
    func updateNSView(_ v: DragView, context: Context) {}
}
struct CapsuleView: View {
    @ObservedObject var controller: Desktop
    @ObservedObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("mode") var mode = 0
    @AppStorage("eco") var eco = false
    @AppStorage("shortcut") var shortcut = "B"
    @AppStorage("opacity") var opacity = 1.0
    @AppStorage("hideFull") var hideFull = false
    @AppStorage("tuck") var tuck = false
    @LocalState var autoOpened = false
    @LocalState private var loss = false
    @LocalState private var banner: String?
    @LocalState private var bannerSerial = 0
    @LocalState private var pendingBanner: String?
    @LocalState private var bannerGate = CapsuleBannerGate.load()
    private var displayEngine: BurnEngine {
        guard mode == 4 else { return controller.engine }
        var config = store.budget
        config.hidden = true
        return BurnEngine(config, at: controller.now, spending: store.spending)
    }
    var body: some View {
        let e = displayEngine
        let c = e.config
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                if let banner, !store.victory {
                    Text(banner)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .transition(.opacity)
                        .id(bannerSerial)
                } else {
                HStack(spacing: 7) {
                    if e.covered {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(jade)
                    } else {
                        Flame(rate: e.rate, live: controller.running && !eco, loss: loss).frame(
                            width: 17, height: 21)
                    }
                    if store.victory {
                        Victory()
                    } else if c.hidden || mode == 4 {
                        Text(e.coverage).bold()
                        Spacer()
                        Text(e.payoff).font(.caption)
                    } else if mode == 1 {
                        Text(e.countdown).bold()
                    } else if mode == 2 {
                        Text(e.allocation).bold()
                    } else {
                        if mode == 0 && (e.workingDay || e.income > 0) { Text("今日净额").font(.system(size: 14, weight: .semibold)) }
                        Spacer(minLength: 3)
                        Text(e.summary)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(e.netColor)
                            .contentTransition(.numericText())
                            .animation(reduce ? nil : .easeOut(duration: 0.22), value: e.net)
                    }
                }.lineLimit(1).minimumScaleFactor(0.55)
                    .transition(.opacity)
                }
                if e.workingDay { Bar(fraction: e.progress, green: true).frame(height: 3) }
            }.frame(height: 48).overlay(Handle(controller: controller).help("点击展开 · 拖动定位 · 右键遮蔽金额"))
            if controller.expanded {
                VStack(alignment: .leading, spacing: 11) {
                    if mode != 1 && !c.hidden {
                        HStack {
                            Text(e.payoff).bold().foregroundStyle(gold)
                            Spacer()
                            if e.workingDay && !c.hidden && !e.covered && e.daily > 0 {
                                Text("还差 " + money(e.remaining, false)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    if e.workingDay && !c.hidden { Score(e: e) }
                    HStack(spacing: 12) {
                        Button(action: controller.record) {
                            Label("记一笔", systemImage: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ink)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(ember, in: Capsule())
                                .contentShape(Rectangle())
                        }
                        Button(action: controller.journal) { Image(systemName: "calendar") }.help("盈亏日历")
                        Button {
                            controller.share(e)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }.help("分享战报")
                            .font(.callout).foregroundStyle(.secondary).fixedSize()
                        Button(action: controller.privacy) { Image(systemName: c.hidden ? "eye.slash" : "eye") }
                            .help("隐私模式")
                        Button(action: controller.setup) { Image(systemName: "gearshape") }.help("设置")
                    }.buttonStyle(.plain)
                    ScrollView { Breakdown(e: e).padding(.vertical, 2) }
                }.padding(.bottom, 16).frame(height: 338).transition(.opacity)
            }
        }.padding(.horizontal, 20).frame(width: 300)
            .background(ink.opacity(0.82)).background(Glass())
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(
                RoundedRectangle(cornerRadius: 24).stroke(
                    loss ? ember.opacity(0.42) : .white.opacity(0.12), lineWidth: 1)
            )
            .animation(reduce ? nil : .easeInOut(duration: 0.45), value: loss)
            .preferredColorScheme(.dark).monospacedDigit()
            .onHover { controller.hover($0) }
            .onChange(of: [String(eco), String(opacity), shortcut, String(hideFull), String(tuck)]) {
                controller.applyOptions()
            }
            .onChange(of: e.covered) { _, value in store.celebrate(value) }
            .onChange(of: store.victory) { _, value in
                if value && !controller.expanded {
                    autoOpened = true
                    controller.toggle()
                }
                if !value && autoOpened {
                    controller.collapse()
                    autoOpened = false
                }
            }
            .onChange(of: e.net, initial: true) { _, _ in loss = e.flameLoss(after: loss) }
            .onChange(of: controller.now, initial: true) { _, _ in observeBannerNodes() }
            .onChange(of: store.lastLocalRecord) { _, record in
                guard let record else { return }
                let privacy = store.budget.hidden || mode == 4
                showBanner(CapsuleCopy.record(
                    income: record.income, wastedSeconds: record.wastedSeconds,
                    voice: store.budget.voice, privacy: privacy))
            }
            .onChange(of: store.victory) { _, value in
                // 回本庆祝优先：庆祝期间到达的文案先存着，庆祝结束后再显示。
                if !value, let pending = pendingBanner {
                    pendingBanner = nil
                    showBanner(pending)
                }
            }
            .animation(reduce ? nil : .easeInOut(duration: 0.3), value: banner)
            .animation(reduce ? nil : .easeInOut(duration: 0.3), value: bannerSerial)
    }
}

extension CapsuleView {
    private func observeBannerNodes() {
        guard store.budget.ready else { return }
        let e = store.engine(at: controller.now)
        let moment = bannerGate.observe(
            day: BudgetConfig.key(e.date), stage: e.stage, covered: e.covered, workingDay: e.workingDay)
        bannerGate.save()
        guard let moment else { return }
        showBanner(CapsuleCopy.node(moment, voice: store.budget.voice, covered: e.covered))
    }

    private func showBanner(_ text: String?) {
        guard let text, !text.isEmpty, !CapsuleCopy.isMinimal(store.budget.voice) else { return }
        if store.victory {
            pendingBanner = text
            return
        }
        bannerSerial += 1
        let serial = bannerSerial
        banner = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(CapsuleCopy.displaySeconds))
            if bannerSerial == serial { banner = nil }
        }
    }
}
