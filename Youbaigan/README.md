# 又白干嘞

用 Xcode 打开 Youbaigan.xcodeproj。工程已生成，无第三方运行时依赖。仅改动目录结构或构建配置时需要用 XcodeGen 执行 xcodegen generate。测试环境为 Xcode 27.3。

- Mac 选择 YoubaiganMac，目标 My Mac，最低 macOS 14。开发时可选 Sign to Run Locally。应用常驻菜单栏，首次设置后显示胶囊。左键展开，拖动头部定位，右键或 Control + Option + Command + P 切换隐私。展开时 Esc 收起。快捷键与其他程序冲突时可用菜单栏。系统设置中开启减弱动态效果可关闭火焰呼吸。
- iPhone 或 iPad 选择 Youbaigan，最低 iOS 17。先在主 App 完成设置，再从桌面添加小号或中号「又白干嘞」。扩展 BurnWidget 嵌入主 App，无须单独运行。真机需为 App 和扩展选同一开发团队，配置 group.cn.hookedstudio.youbaigan 及对应签名描述文件。未配置团队或注册任何账号资源。
- 主程序 ID 为 cn.hookedstudio.youbaigan，扩展 ID 为 cn.hookedstudio.youbaigan.widget。Mac 沙盒仅使用用户选取文件读写能力。预算保存在本机偏好中，iOS 使用 App Group，同一设备的 Widget 与 App 共享。没有跨设备同步。系统调度可能延迟小组件更新，隐私开关也可能存在延迟。分享默认隐藏金额，仍显示分类名称、占比和打工天数，导出前请检查自定义分类。
- 默认每月计薪 21.75 天，09:00–18:00 连续计薪，周六日不计薪。可调整，不含法定假日、调休、午休或跨午夜排班。每月为生活打工的天数等于月预算除以税后月薪再乘计薪天数。回本指今天累计收入达到全天预算，与净额转正分开计算。燃烧按每自然月天数和每天 86400 秒折算，按本地午夜起的实际秒数现算，夏令时切换日有一小时差异。回本时间显示到分钟，进度基于实际秒数。
- 测试命令在工程根目录执行。

```sh
swiftc Shared/BurnEngine.swift Tests/main.swift -o /tmp/YoubaiganEngineTests
/tmp/YoubaiganEngineTests
xcodebuild -project Youbaigan.xcodeproj -scheme YoubaiganMac -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
xcodebuild -project Youbaigan.xcodeproj -scheme Youbaigan -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

首轮验收建议覆盖外接屏拔插、拖动及重启、休眠跨日、隐私切换后 Widget 生效时间、PNG 像素与系统分享。正式图标待接入。未做商店提交。
