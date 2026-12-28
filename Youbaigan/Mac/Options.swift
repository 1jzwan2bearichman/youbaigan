import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

let modes = ["经典", "回本", "打工", "极简", "隐私"]

struct MacOptions: View {
    @AppStorage("mode") var mode = 0
    @AppStorage("hover") var hover = false
    @AppStorage("tuck") var tuck = false
    @AppStorage("hideFull") var hideFull = false
    @AppStorage("eco") var eco = false
    @AppStorage("opacity") var opacity = 1.0
    @AppStorage("shortcut") var shortcut = "B"
    @LocalState var login = SMAppService.mainApp.status == .enabled
    @LocalState var error = ""
    var body: some View {
        Picker("胶囊显示", selection: $mode) {
            ForEach(modes.indices, id: \.self) { Text(modes[$0]).tag($0) }
        }
        Toggle("登录时启动", isOn: $login).onChange(of: login) { _, value in
            do {
                if value {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                if SMAppService.mainApp.status == .requiresApproval { error = "请在系统设置的登录项中允许启动。" }
            } catch { self.error = error.localizedDescription }
        }
        if !error.isEmpty { Text(error).foregroundStyle(ember) }
        Toggle("悬停展开", isOn: $hover)
        Toggle("贴边自动收纳", isOn: $tuck)
        Toggle("全屏时隐藏", isOn: $hideFull)
        Toggle("低功耗 · 每 15 秒刷新", isOn: $eco)
        HStack {
            Text("透明度")
            Slider(value: $opacity, in: 0.35...1)
        }
        Picker("快速记账 ⌥⌘", selection: $shortcut) {
            ForEach(["B", "J", "R", "K", "关闭"], id: \.self) { Text($0) }
        }
    }
}

extension Desktop {
    func applyOptions() {
        let prefs = UserDefaults.standard
        panel.collectionBehavior =
            prefs.bool(forKey: "hideFull")
            ? [.canJoinAllSpaces, .stationary, .fullScreenNone]
            : [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.alphaValue = prefs.object(forKey: "opacity") as? Double ?? 1
        if let quick {
            UnregisterEventHotKey(quick)
            self.quick = nil
        }
        let letters = ["B": kVK_ANSI_B, "J": kVK_ANSI_J, "R": kVK_ANSI_R, "K": kVK_ANSI_K]
        if let code = letters[prefs.string(forKey: "shortcut") ?? "B"] {
            let result = RegisterEventHotKey(
                UInt32(code), UInt32(optionKey | cmdKey), EventHotKeyID(signature: 0x5942_474E, id: 3),
                GetApplicationEventTarget(), 0, &quick)
            if result != noErr { store.status = "快捷键注册失败，请换一个组合。" }
        }
        refresh()
        clamp()
    }
    func wheel(_ delta: CGFloat) {
        guard abs(delta) > 0, Date().timeIntervalSince(lastWheel) > 0.45 else { return }
        lastWheel = Date()
        let d = UserDefaults.standard
        d.set(
            (d.integer(forKey: "mode") + (delta > 0 ? 1 : modes.count - 1)) % modes.count, forKey: "mode")
    }
    func hover(_ inside: Bool) {
        hovering = inside
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(inside ? 220 : 480))
            guard !Task.isCancelled else { return }
            if UserDefaults.standard.bool(forKey: "hover"), inside != expanded {
                toggle()
            } else {
                clamp()
            }
        }
    }
    func tuckFrame(_ r: CGRect, _ bounds: CGRect) -> CGRect {
        guard !hovering, !expanded, UserDefaults.standard.bool(forKey: "tuck") else { return r }
        var f = r
        if abs(r.minX - bounds.minX) < 1 {
            f.origin.x -= r.width - 22
        } else if abs(r.maxX - bounds.maxX) < 1 {
            f.origin.x += r.width - 22
        } else if abs(r.maxY - bounds.maxY) < 1 {
            f.origin.y += 33
        } else if abs(r.minY - bounds.minY) < 1 {
            f.origin.y -= 33
        }
        return f
    }
}
