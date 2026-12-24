# 「又白干嘞」产品与工程设计规格书（SPEC.md）

> 文档状态：v1.0（项目启动基线）
> 定位：「好下班嘞」同家族姊妹篇 · 免费 App · macOS + iOS 双端（含 iOS WidgetKit 桌面小组件）
> 协作分工：ChatGPT 负责源码实现（`Youbaigan/`），Gemini 负责美术资产（`design/`），头号助理负责构建验证与截图验收（`screenshots/`）

---

## 1. 产品定位与核心玩法（设计拼法）

- **产品形态**：独立免费 App，与「好下班嘞」共享黑色灵动岛胶囊基因，但专注「消费燃烧与回本感知」，不修改「好下班嘞」现有代码。
- **核心设计拼法 = 又白干嘞 + 回本时间 + 首次生存报告**：
  1. **「又白干嘞」实时燃烧**：以 `¥X.XXXX/秒` 可视化今日固定与日常支出燃烧，与「今日已赚」实时赛跑；净赚变翡翠绿、净亏冒余烬火，配扎心幽默短句。
  2. **回本时间（Break-even Time）**：实时计算今天几点几分赚回今日总固定支出（例如「今日 14:22 回本，距离回本还差 1 小时 18 分」；已回本则显示「已于 14:22 回本，此后每一秒归你」）。
  3. **首次生存报告（Onboarding Survival Report）**：新用户首次填完月薪、工作制与主要支出预算（房租、车贷/租电、吃饭、咖啡杂项等）后，立即生成一张专属「生存基线报告」，展示每日固定燃烧额、每秒烧速、每日回本时刻与「每天替谁打工最长」的一句话总结，作为首次打开的情感钩子，并支持直接进入桌面胶囊或生成首张脱敏分享图。

---

## 2. 必补产品与合规边界

1. **隐私模式（一键遮蔽 / 老板键）**
   - 支持在胶囊右键/展开面板、菜单栏以及全局快捷键一键切换「隐私模式」。
   - 开启后隐藏具体月薪、今日已赚与精确金额，改以 `¥***.**` 或「回本进度 % / 净结余率」展示，适合工位防窥。
   - iOS 端主 App 与 WidgetKit 小组件通过 App Groups 同步隐私模式开关状态。
2. **分享图脱敏（默认开启）**
   - 一键生成分享图默认隐藏真实月薪与精确金额，仅保留：今日状态（净赚/净亏）、支出占比条（如 房租 51% / 吃饭 23% / 车贷 14%）、回本时间、燃烧等级与扎心金句。
   - 导出前提供显式勾选「显示具体金额」，由用户主动确认后才渲染数字。
3. **按预算估算说明**
   - 在首次引导页、设置页底部及分享图极小字注明：「本工具数据基于你自行填写的月预算与固定支出按时间均匀折算，仅作娱乐与消费感知参考，不构成实际账单或财务建议。」
   - 全程纯本地存储（`UserDefaults` / App Groups），零账号、零联网、零隐私数据上传。

---

## 3. macOS 端视觉与交互设计

### 3.1 尺寸与布局
- **收起态（桌面常驻）**：约 `300 × 48 pt`，全胶囊圆角 `24 pt`。
  - **左区**：动态火苗图标 + 实时燃烧速率（如 `¥0.0086/秒`）。
  - **右区**：今日净额（净赚 `+¥155.52` 翡翠绿 / 净亏 `-¥18.24` 余烬橙红），隐私模式下切换为回本进度（如 `回本 68%`）。
  - **底部双轨赛跑**：左右内缩 `20 pt`，上轨「今日已赚」、下轨「今日已烧」，单轨高 `2 pt`、轨间距 `1.5 pt`，两条共用同一刻度 `max(已赚, 已烧)`，长度直观赛跑。
- **展开态（点击向下弹性展开）**：约 `300 × 304 pt`，圆角 `24 pt`，**顶边锚定不动**。
  - 顶部沿用胶囊头 + **回本时间胶囊条**（如 `14:22 回本 · 还差 38 分钟`）。
  - 中部：**今日已赚 vs 今日已烧** 双条对比 + **分类实时燃烧明细**（房租、车贷/租电、吃饭、咖啡与杂项等，含金额、占比条与每秒烧速）。
  - 下部：扎心幽默短句卡片（按净赚 / 临近回本 / 刚转亏 / 高速燃烧等状态动态匹配）。
  - 底部操作栏：「一键生成分享图」主按钮 + 隐私模式图标 + 设置图标；按 `Esc` 或点击外部自动收起。

### 3.2 视觉材质与色彩体系
- **材质**：毛玻璃黑——`NSVisualEffectView`（`.hudWindow` / `.behindWindow`）叠加 `#0B0C0E`（约 82% 不透明度）深色底，外描边 `1px rgba(255, 255, 255, 0.10)`，微弱环境阴影。
- **主色板**：
  - 净赚翡翠绿：`#22C55E`
  - 燃烧余烬橙红：`#FF6B2C → #FF3B30`（渐变）
  - 净亏边缘热晕：`#FF5A1F`（`opacity 0.22`，半径 `14 pt`，克制不刺眼）
  - 辅助文字：`rgba(255, 255, 255, 0.48)`
- **字体与数字**：`SF Pro Display` + `PingFang SC`，所有动态数值强制 `.monospacedDigit()`（`tabular-nums`），杜绝数字跳动引起的横向抖动。

---

## 4. 动效规格（可直接照写 SwiftUI / AppKit）

1. **火焰随燃烧速率变化**
   - 速率归一化：`t = clamp((burnPerSec - minRate) / (maxRate - minRate), 0, 1)`
   - 缩放：`scale = 0.85 + 0.50 * t`（范围 `0.85 → 1.35`）
   - 呼吸周期：`duration = 1.6 - 0.9 * t`（范围 `1.6s → 0.7s`），`.easeInOut(duration: duration).repeatForever(autoreverses: true)`
   - 双层矢量火焰错相位微摆（`scaleY: 0.94 ↔ 1.06`，`rotation: ±2.5°`），交由 Core Animation 合成，不用逐帧位图。
2. **双轨进度条赛跑与数字滚动**
   - 进度条宽度每秒更新目标值，采用 `.linear(duration: 1.0)` 连续推进。
   - 金额数字采用 `.contentTransition(.numericText(countsDown: false))` + `.easeOut(duration: 0.22)`。
3. **净赚 ⇄ 净亏状态切换**
   - 色彩与边缘热晕：`.easeInOut(duration: 0.45)`。
   - 跨过盈亏线转亏瞬间，火苗触发强调弹跳：`.spring(response: 0.35, dampingFraction: 0.60)`。
   - **防抖迟滞**：净额处于 `[-¥1.00, +¥1.00]` 区间时维持上一状态，避免零点附近频繁闪烁。
4. **展开 / 收起**
   - 展开：`.spring(response: 0.42, dampingFraction: 0.78)`；明细内容延迟 `0.08s` 以 `.easeOut(duration: 0.18)` 淡入。
   - 收起：明细先 `0.10s` 淡出，窗口以 `.spring(response: 0.32, dampingFraction: 0.90)` 缩回，防止文字被裁切。
5. **减弱动态效果（Reduce Motion）**
   - 监听 `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`（iOS 侧监听 `@Environment(\.accessibilityReduceMotion)`），开启后关闭火焰呼吸与弹跳，仅保留数值与进度更新。

---

## 5. macOS 核心工程实现约束

- **常驻窗口不抢焦点**
  - 使用 `NSPanel`（`.borderless` + `.nonactivatingPanel`），`level = .floating`（可配置 `.statusBar`），`collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]`。
  - 坐标持久化到 `UserDefaults`，监听 `NSApplication.didChangeScreenParametersNotification`，在拔插外接显示器或改分辨率时自动校正回 `visibleFrame`。
  - 展开时只改高度并同步下移 `origin.y`（macOS 左下原点），保持胶囊顶边不动。
- **时间戳现算与低能耗**
  - 所有金额由 `now - dayStart` 时间戳实时计算，严禁定时器累加，休眠唤醒零漂移。
  - 定时器采用 `1.0s`（或 `0.5s`）+ `tolerance = 0.1s` 让系统合并唤醒；不需要 60fps，CPU 占用控制在 `< 1%`。
  - 监听 `NSWorkspace.screensDidSleepNotification`、锁屏事件与 `NSWindow.occlusionState`（窗口被完全遮挡时），自动暂停定时器；恢复可见后立即按时间戳重算。
- **App Sandbox 分享图生成**
  - 使用 SwiftUI `ImageRenderer`（macOS 13+ / iOS 16+）离屏渲染专用静态 `ShareCardView`（`360×480 pt`，`scale = 3.0` 输出 `1080×1440 px` PNG，固定 `.colorScheme(.dark)`）。
  - 零录屏权限、零截屏半帧问题；支持「复制到剪贴板」（`NSPasteboard`）、「保存文件」（`NSSavePanel`）与系统分享（`NSSharingServicePicker`）。

---

## 6. iOS 端与 WidgetKit 桌面小组件规格

### 6.1 共享核心层（macOS + iOS 复用）
- 抽离纯 Swift `BurnEngine` 与 `BudgetConfig` 模型（支持 App Groups 共享 `UserDefaults(suiteName:)`），统一计算：每秒燃烧额、今日已赚、今日已烧、今日净额、各分类累计燃烧、回本时刻与脱敏展示文本。

### 6.2 iOS SwiftUI 主 App
- **首次生存报告流**：3 步极简填写（月薪 & 工作时段 → 月固定支出分类 → 立即生成首份生存报告卡片）。
- **主界面**：顶部动态火苗与今日净额 / 回本时间大卡、双轨赛跑条、支出分类实时燃烧列表、扎心短句、顶部一键隐私开关与「生成脱敏分享图」按钮（调用 `ShareLink` / `UIActivityViewController`）。

### 6.3 WidgetKit 桌面小组件（`systemSmall` + `systemMedium`）
- **小号组件（`systemSmall`）**：火苗状态 + 今日净额（隐私模式显回本 %）+ 回本时间（如 `14:22 回本`）+ 极简双轨进度条。
- **中号组件（`systemMedium`）**：左半区展示火苗、今日净额、每秒燃烧速率与回本时间；右半区展示双轨赛跑与 Top 3 支出分类燃烧进度。
- **Timeline 刷新策略（分钟级预计算）**：
  - WidgetKit 不支持秒级常驻定时器；`TimelineProvider` 在每次刷新时基于当前时间戳**一次性预计算未来 60 分钟的分钟级 `TimelineEntry`**（每 1 分钟 1 条，共 60 条），`policy: .atEnd`。
  - 如需平滑秒感，回本倒计时可借助 SwiftUI `Text(targetDate, style: .timer)` 系统级倒计时文本，不消耗额外 Widget 刷新预算。
  - 用户在主 App 修改预算或切换隐私模式时，立即写入 App Groups 并调用 `WidgetCenter.shared.reloadAllTimelines()`。

---

## 7. 目录约定

```text
~/Desktop/又白干嘞/
├── Youbaigan/    # macOS + iOS SwiftUI 源码与 WidgetKit Extension
├── design/       # 美术资产（AppIcon、火焰矢量、分享图底纹、商店截图）
├── docs/         # SPEC.md 及后续版本变更文档
└── screenshots/  # 构建与真机/模拟器验收截图
```
