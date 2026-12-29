import Carbon.HIToolbox
import SwiftUI

@main struct MacApp: App {
    @NSApplicationDelegateAdaptor(Desktop.self) var desktop
    var body: some Scene {
        MenuBarExtra("又白干嘞", systemImage: "flame.fill") {
            MenuStatus(store: desktop.store, desktop: desktop)
            Button("显示胶囊") { desktop.show() }
            Button("切换隐私模式  ⌃⌥⌘P") { desktop.privacy() }
            if desktop.store.budget.ready {
                Button("记一笔 · 试算") { desktop.record() }
                Button("盈亏日历") { desktop.journal() }
            }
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
                let e = desktop.running ? desktop.engine : store.engine(at: tick.date)
                Text(e.menuStatus)
            }
        }
    }
}

// Persist only the collapsed frame. Expanded content can shift up temporarily.
enum CapsulePlacement {
    static func fit(_ frame: CGRect, in bounds: CGRect, snap: Bool = false) -> CGRect {
        var r = frame
        r.origin.x = max(bounds.minX, min(r.minX, bounds.maxX - r.width))
        r.origin.y = max(bounds.minY, min(r.minY, bounds.maxY - r.height))
        if snap {
            let distances = [
                r.minX - bounds.minX, bounds.maxX - r.maxX,
                r.minY - bounds.minY, bounds.maxY - r.maxY,
            ]
            switch distances.firstIndex(of: distances.min()!) {
            case 0: r.origin.x = bounds.minX
            case 1: r.origin.x = bounds.maxX - r.width
            case 2: r.origin.y = bounds.minY
            default: r.origin.y = bounds.maxY - r.height
            }
        }
        return r
    }

    static func collapsed(_ frame: CGRect, in bounds: CGRect) -> CGRect {
        let y = frame.minY == bounds.minY ? bounds.minY : frame.maxY - 48
        return CGRect(x: frame.minX, y: y, width: frame.width, height: 48)
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
@MainActor final class Desktop: NSObject, NSApplicationDelegate, ObservableObject {
    let store = Store()
    @Published var now = Date()
    var engine: BurnEngine { store.engine(at: now) }
    @Published var expanded = false
    @Published var running = false
    var quick: EventHotKeyRef?
    var lastWheel = Date.distantPast
    var hoverTask: Task<Void, Never>?
    var hovering = false
    var panel: FloatingPanel!
    private var dialog: NSWindow?
    private var timer: Timer?
    private var sleeping = false
    private var locked = false
    private var key: EventHotKeyRef?
    private var escape: EventHotKeyRef?
    private var outside: Any?
    func applicationDidBecomeActive(_ notification: Notification) { store.syncWithCloud() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 48),
            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let host = NSHostingView(rootView: CapsuleView(controller: self, store: store))
        host.sizingOptions = []
        panel.contentView = host
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let pos =
            UserDefaults.standard.string(forKey: "position").map(NSPointFromString)
            ?? NSPoint(x: screen.midX - 150, y: screen.maxY - 14)
        panel.setFrameTopLeftPoint(pos)
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(restoreScreen), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(refresh), name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(self, selector: #selector(display(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(display(_:)), name: Notification.Name(name), object: nil)
        }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let context, let event else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard id.signature == 0x5942_474E else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<Desktop>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated {
                    if id.id == 1 {
                        owner.privacy()
                    } else if id.id == 3 {
                        owner.record()
                    } else {
                        owner.collapse()
                    }
                }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: 0x5942_474E, id: 1), GetApplicationEventTarget(), 0, &key)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.collapse()
        }
        restoreScreen()
        applyOptions()
        if store.budget.ready { show() } else { setup() }
    }
    @objc func display(_ n: Notification) {
        switch n.name {
        case NSWorkspace.screensDidSleepNotification: sleeping = true
        case NSWorkspace.screensDidWakeNotification: sleeping = false
        default: locked = n.name.rawValue == "com.apple.screenIsLocked"
        }
        store.expire()
        refresh()
    }
    @objc func refresh() {
        running = !sleeping && !locked && panel.occlusionState.contains(.visible)
        timer?.invalidate()
        if running {
            now = Date()
            timer = Timer.scheduledTimer(
                withTimeInterval: UserDefaults.standard.bool(forKey: "eco") ? 15 : 1, repeats: true
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.now = Date() }
            }
            timer?.tolerance = 0.1
        }
    }
    func show() {
        guard store.budget.ready else {
            setup()
            return
        }
        clamp()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        refresh()
    }
    private var anchor: CGRect?
    private func saveAnchor(_ frame: CGRect) {
        anchor = frame
        let point = NSPoint(x: frame.minX, y: frame.maxY)
        let d = UserDefaults.standard
        d.set(NSStringFromPoint(point), forKey: "position")
        if let screen = panel.screen {
            let key = displayKey(screen)
            d.set(
                NSStringFromPoint(NSPoint(x: point.x - screen.frame.minX, y: point.y - screen.frame.minY)),
                forKey: key)
        }
    }
    func finishDrag() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame
        let r = CapsulePlacement.fit(panel.frame, in: bounds, snap: true)
        saveAnchor(CapsulePlacement.collapsed(r, in: bounds))
        panel.setFrame(r, display: true)
    }
    func displayKey(_ screen: NSScreen) -> String {
        "display."
            + String(
                describing: screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                    ?? screen.localizedName)
    }
    @objc func restoreScreen() {
        if let screen = panel.screen ?? NSScreen.main,
            let stored = UserDefaults.standard.string(forKey: displayKey(screen))
        {
            let p = NSPointFromString(stored)
            anchor = CGRect(x: p.x + screen.frame.minX, y: p.y + screen.frame.minY - 48, width: 300, height: 48)
        }
        clamp()
    }
    @objc func clamp() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame
        let base = CapsulePlacement.fit(anchor ?? panel.frame, in: bounds)
        saveAnchor(base)
        var r = base
        if expanded {
            r.size.height = 386
            r.origin.y = base.maxY - r.height
        }
        panel.setFrame(tuckFrame(CapsulePlacement.fit(r, in: bounds), bounds), display: true)
    }
    func collapse() { if expanded { toggle() } }
    func toggle() {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? nil : .spring(response: 0.42, dampingFraction: 0.78)) { expanded.toggle() }
        clamp()
        if expanded {
            RegisterEventHotKey(
                UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x5942_474E, id: 2), GetApplicationEventTarget(),
                0, &escape)
        } else if let escape {
            UnregisterEventHotKey(escape)
            self.escape = nil
        }
    }
    func privacy() {
        guard store.budget.ready else { return }
        dialog?.close()
        store.toggle()
    }
    func present<V: View>(_ view: V, size: NSSize) {
        collapse()
        dialog?.close()
        let w = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable], backing: .buffered,
            defer: false)
        w.isReleasedWhenClosed = false
        w.title = "又白干嘞"
        w.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        w.center()
        dialog = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    func journal() {
        present(
            Journal(store: store, onClose: { [weak self] in self?.dialog?.close() }),
            size: NSSize(width: 440, height: 640))
    }
    func record() {
        guard store.budget.ready else {
            setup()
            return
        }
        present(
            SpendingSheet(store: store) { [weak self] in self?.dialog?.close() },
            size: NSSize(width: 390, height: 480))
    }
    func setup() {
        present(
            Setup(store: store) { [weak self] in
                self?.dialog?.close()
                self?.show()
            }, size: NSSize(width: 430, height: 540))
    }
    func share(_ e: BurnEngine) {
        present(
            ShareView(onClose: { [weak self] in self?.dialog?.close() }, e: e),
            size: NSSize(width: 390, height: 590))
    }
}
