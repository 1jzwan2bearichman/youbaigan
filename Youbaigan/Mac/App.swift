import SwiftUI
import Carbon.HIToolbox

@main struct MacApp: App {
    @NSApplicationDelegateAdaptor(Desktop.self) var desktop
    var body: some Scene {
        MenuBarExtra("又白干嘞",systemImage:"flame.fill") {
            MenuStatus(store: desktop.store, desktop: desktop)
            Button("显示胶囊") { desktop.show() }
            Button("切换隐私模式  ⌃⌥⌘P") { desktop.privacy() }
            Button("预算设置") { desktop.setup() }
            Divider()
            Button("退出又白干嘞") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
    }
}
private struct MenuStatus: View {
    @ObservedObject var store: Store
    @ObservedObject var desktop: Desktop
    var body: some View {
        if store.budget.ready {
            // The capsule timer stops while occluded. Keep the open menu current.
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                let e = desktop.running ? desktop.engine : BurnEngine(store.budget, at: tick.date)
                Text(e.stage.rawValue + " · " + e.payoff)
            }
        }
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
@MainActor final class Desktop: NSObject, NSApplicationDelegate, ObservableObject {
    let store = Store()
    @Published var now = Date()
    var engine: BurnEngine { BurnEngine(store.budget, at: now) }
    @Published var expanded = false
    @Published var running = false
    private var panel: FloatingPanel!
    private var dialog: NSWindow?
    private var timer: Timer?
    private var sleeping = false
    private var locked = false
    private var key: EventHotKeyRef?
    private var escape: EventHotKeyRef?
    private var outside: Any?
    func applicationDidFinishLaunching(_ notification:Notification) {
        panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:300,height:48),
                              styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.stationary,.fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let host = NSHostingView(rootView:CapsuleView(controller:self,store:store))
        host.sizingOptions = []
        panel.contentView = host
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let pos = UserDefaults.standard.string(forKey:"position").map(NSPointFromString)
            ?? NSPoint(x:screen.midX-150,y:screen.maxY-14)
        panel.setFrameTopLeftPoint(pos)
        let center = NotificationCenter.default
        center.addObserver(self,selector:#selector(clamp),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        center.addObserver(self,selector:#selector(refresh),name:NSWindow.didChangeOcclusionStateNotification,object:panel)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self,selector:#selector(display(_:)),name:name,object:nil)
        }
        for name in ["com.apple.screenIsLocked","com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self,selector:#selector(display(_:)),name:Notification.Name(name),object:nil)
        }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let context,let event else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard id.signature == 0x5942474E else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Desktop>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { if id.id == 1 { owner.privacy() } else { owner.collapse() } }
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_P),UInt32(controlKey|optionKey|cmdKey),EventHotKeyID(signature:0x5942474E,id:1),GetApplicationEventTarget(),0,&key)
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in self?.collapse() }
        if store.budget.ready { show() } else { setup() }
    }
    @objc func display(_ n:Notification) {
        switch n.name {
        case NSWorkspace.screensDidSleepNotification: sleeping = true
        case NSWorkspace.screensDidWakeNotification: sleeping = false
        default: locked = n.name.rawValue == "com.apple.screenIsLocked"
        }
        refresh()
    }
    @objc func refresh() {
        running = !sleeping && !locked && panel.occlusionState.contains(.visible)
        timer?.invalidate()
        if running {
            now = Date()
            timer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated { self?.now = Date() }
            }
            timer?.tolerance = 0.1
        }
    }
    func show() {
        guard store.budget.ready else { setup(); return }
        clamp()
        panel.orderFrontRegardless()
        refresh()
    }
    @objc func clamp() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame
        var r = panel.frame
        r.origin.x = max(bounds.minX,min(r.minX,bounds.maxX-r.width))
        r.origin.y = max(bounds.minY,min(r.minY,bounds.maxY-r.height))
        panel.setFrame(r,display:true)
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x:r.minX,y:r.maxY)),forKey:"position")
    }
    func collapse() { if expanded { toggle() } }
    func toggle() {
        let top = panel.frame.maxY
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? nil : .spring(response:0.42,dampingFraction:0.78)) { expanded.toggle() }
        var r = panel.frame
        r.size.height = expanded ? 304 : 48
        r.origin.y = top-r.height
        panel.setFrame(r,display:true)
        clamp()
        if expanded {
            RegisterEventHotKey(UInt32(kVK_Escape),0,EventHotKeyID(signature:0x5942474E,id:2),GetApplicationEventTarget(),0,&escape)
        } else if let escape { UnregisterEventHotKey(escape); self.escape = nil }
    }
    func privacy() {
        guard store.budget.ready else { return }
        dialog?.close()
        store.toggle()
    }
    func present<V:View>(_ view:V, size:NSSize) {
        collapse()
        dialog?.close()
        let w = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.title = "又白干嘞"
        w.contentView = NSHostingView(rootView:view.frame(width:size.width,height:size.height))
        w.center()
        dialog = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    func setup() {
        present(Setup(store:store) { [weak self] in self?.dialog?.close(); self?.show() },size:NSSize(width:430,height:540))
    }
    func share(_ e: BurnEngine) {
        present(ShareView(onClose:{ [weak self] in self?.dialog?.close() },e:e),size:NSSize(width:390,height:590))
    }
}
