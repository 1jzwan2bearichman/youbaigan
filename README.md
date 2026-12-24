# 又白干嘞（Youbaigan）

「好下班嘞」姊妹篇 · 免费的 **macOS + iOS + WidgetKit** 工资燃烧可视化小工具。

实时把月度固定支出（房租、车贷、吃饭、其他等）按秒折算成燃烧速率（`¥X.XXXX/秒`），与「今日已赚」双轨赛跑：净赚呈翡翠绿、净亏冒余烬橙红，搭配回本时间、分类燃烧明细、隐私模式与默认脱敏分享图。

> 口径说明：按预算估算，所有数据基于用户自行填写的月预算与固定支出按时间均匀折算，仅作娱乐与消费感知参考，不构成实际账单或财务建议。

## 目录结构

```text
.
├── Youbaigan/          # Xcode 工程（Shared / Mac / iOS / Widget / Tests）
├── docs/
│   └── SPEC.md         # 产品设计、动效、工程与 iOS/WidgetKit 规格说明
├── design/
│   └── icon-1024.png   # 「胶囊核心」初版 1024×1024 应用图标
└── screenshots/        # 独立构建与实机/模拟器验收截图
    ├── mac-capsule.png     # macOS 常驻悬浮胶囊（300×48 pt）
    ├── mac-expanded.png    # macOS 展开态（分类燃烧 + 文案 + 分享入口）
    ├── ios-setup.png       # iOS 首次预算设置向导
    ├── ios-app.png         # iOS 今日战况与回本时间主界面
    └── ios-widget.png      # iOS 桌面 WidgetKit 小号 + 中号小组件
```

## 界面预览

| macOS 常驻胶囊 | macOS 展开态 |
| :---: | :---: |
| ![macOS Capsule](screenshots/mac-capsule.png) | ![macOS Expanded](screenshots/mac-expanded.png) |

| iOS 首次设置 | iOS 今日战况 | iOS 桌面小组件（小 + 中） |
| :---: | :---: | :---: |
| ![iOS Setup](screenshots/ios-setup.png) | ![iOS App](screenshots/ios-app.png) | ![iOS Widget](screenshots/ios-widget.png) |

## 本地构建与测试

在 `Youbaigan/` 目录下执行（环境：Xcode 27.3，macOS 14+ / iOS 17+）：

```sh
# 核心计算测试
swiftc Shared/BurnEngine.swift Tests/main.swift -o /tmp/YoubaiganEngineTests && /tmp/YoubaiganEngineTests

# macOS App
xcodebuild -project Youbaigan.xcodeproj -scheme YoubaiganMac -destination 'platform=macOS' build

# iOS 模拟器 App（含嵌入式 BurnWidget.appex）
xcodebuild -project Youbaigan.xcodeproj -scheme Youbaigan -sdk iphonesimulator build
```
