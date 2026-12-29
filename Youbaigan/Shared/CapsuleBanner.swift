import Foundation

// Mac 胶囊顶栏的临时文案：节点选择、同日去重、记一笔文案。纯 Foundation，便于命令行单测。
enum CapsuleMoment: String, Codable, CaseIterable {
    case startWork, lunch, covered, lastHour, offWork
}

struct CapsuleBannerState: Codable, Equatable {
    var day = ""
    var fired: Set<String> = []
    var stage: String?
    var covered: Bool?
}

enum CapsuleCopy {
    static let displaySeconds = 5.5
    static let maxLength = 16

    static func isMinimal(_ voice: String?) -> Bool { voice == "极简" }
    static func isGentle(_ voice: String?) -> Bool { voice == "温柔" }

    /// 节点文案。极简返回 nil。privacy 只影响是否允许出现任何数字以外的内容；这里的节点文案本身不含金额。
    static func node(_ moment: CapsuleMoment, voice: String?, covered: Bool) -> String? {
        if isMinimal(voice) { return nil }
        if isGentle(voice) {
            switch moment {
            case .startWork: return "新的一天，按自己的节奏来"
            case .lunch: return "慢慢吃，好好休息"
            case .covered: return "生活费攒够了，辛苦啦"
            case .lastHour: return "快下班了，再稳稳收个尾"
            case .offWork: return covered ? "今天的份攒够了，早点休息" : "今天就到这里，早点休息"
            }
        }
        switch moment {
        case .startWork: return "开工了，生活费已经在等你"
        case .lunch: return "工资午休中，生活费没休息"
        case .covered: return "回本了，接下来给自己打工"
        case .lastHour: return "最后一小时，别提前开溜"
        case .offWork: return covered ? "今天没白干，收工" : "到点了，今天先这样"
        }
    }

    /// 记一笔文案。wastedSeconds 为这笔支出折算的工时（金额 / 时薪），只在毒舌档用于「又白干了 X 分钟」。
    /// 任何档位都不输出金额；privacy 下同样只给通用或时间类说法。
    static func record(income: Bool, wastedSeconds: Double?, voice: String?, privacy: Bool) -> String? {
        if isMinimal(voice) { return nil }
        if isGentle(voice) {
            return income ? "这笔收入，让今天轻松点" : "记下了，慢慢来就好"
        }
        if income { return "意外之财，回本提前了" }
        if let span = laborSpan(wastedSeconds) { return "又白干了 " + span }
        return privacy ? "又记了一笔，接着干吧" : "钱走了，工时又搭进去了"
    }

    /// 把秒数写成短时长；无法计算时返回 nil。
    static func laborSpan(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds > 0 else { return nil }
        if seconds < 59.999 { return "不到 1 分钟" }
        let minutes = Int(min(1e9, (seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) 分钟" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 100 { return "\(hours) 小时" }
        return rest == 0 ? "\(hours) 小时" : "\(hours) 小时 \(rest) 分"
    }
}

struct CapsuleBannerGate {
    var state = CapsuleBannerState()
    static let storageKey = "capsule.banner.state"

    static func load(_ defaults: UserDefaults = .standard) -> CapsuleBannerGate {
        guard let data = defaults.data(forKey: storageKey),
              let value = try? JSONDecoder().decode(CapsuleBannerState.self, from: data)
        else { return CapsuleBannerGate() }
        return CapsuleBannerGate(state: value)
    }

    func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Self.storageKey) }
    }

    /// 观察一次当前状态，返回这次应当展示的节点（已按同日去重）。极简档仍记录已触发，避免之后切回毒舌时补弹。
    mutating func observe(day: String, stage: BurnEngine.Stage, covered: Bool, workingDay: Bool) -> CapsuleMoment? {
        if state.day != day {
            state = CapsuleBannerState(day: day)
        }
        let previousCovered = state.covered
        state.stage = stage.rawValue
        state.covered = covered

        var chosen: CapsuleMoment?
        if workingDay {
            // 已经过了的更早节点不再补弹，避免午休结束后回到 .working 时才说「开工」。
            switch stage {
            case .lunch:
                state.fired.insert(CapsuleMoment.startWork.rawValue)
            case .lastHour:
                state.fired.insert(CapsuleMoment.startWork.rawValue)
                state.fired.insert(CapsuleMoment.lunch.rawValue)
            case .after:
                state.fired.insert(CapsuleMoment.startWork.rawValue)
                state.fired.insert(CapsuleMoment.lunch.rawValue)
                state.fired.insert(CapsuleMoment.lastHour.rawValue)
            default:
                break
            }
            let current: CapsuleMoment?
            switch stage {
            case .working: current = .startWork
            case .lunch: current = .lunch
            case .lastHour: current = .lastHour
            case .after: current = .offWork
            default: current = nil
            }
            if let current, !state.fired.contains(current.rawValue) {
                state.fired.insert(current.rawValue)
                chosen = current
            }
        }

        if let previousCovered, !previousCovered, covered, workingDay,
           !state.fired.contains(CapsuleMoment.covered.rawValue) {
            state.fired.insert(CapsuleMoment.covered.rawValue)
            chosen = .covered
        }
        return chosen
    }
}
