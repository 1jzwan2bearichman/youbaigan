# 构建与验证

用 Xcode 打开 Youbaigan.xcodeproj。工程文件已提交，修改项目结构或权限后用 XcodeGen 在本目录运行 xcodegen generate。无第三方运行时依赖。

| Scheme | 最低版本 | 用途 |
| --- | --- | --- |
| YoubaiganMac | macOS 14 | 菜单栏和悬浮胶囊 |
| Youbaigan | iOS 17 | iPhone、iPad、WidgetKit、实时活动和 UI 测试 |
| YoubaiganWatch | watchOS 10 | 随手机应用嵌入的手表伴侣 |

## 本地检查

在本目录执行。模拟器构建需要 Xcode 安装 iOS 和 watchOS SDK。

```sh
swiftc Shared/BurnEngine.swift Shared/CloudSyncCore.swift Shared/CloudKitTransport.swift Shared/CapsuleBanner.swift Tests/main.swift -o /tmp/YoubaiganEngineTests
/tmp/YoubaiganEngineTests
xcodebuild -project Youbaigan.xcodeproj -scheme YoubaiganMac -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Youbaigan.xcodeproj -scheme Youbaigan -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

首次使用流程测试会写入虚构预算。请选择全新模拟器，设置 SIMULATOR_ID 为设备 UDID。已有预算时跳过。

```sh
xcodebuild -project Youbaigan.xcodeproj -scheme Youbaigan -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO test
```

## 真机签名

四个应用及扩展 target 已配置同一开发团队和自动签名。手机与组件通过 App Group `group.cn.hookedstudio.youbaigan` 共享本机数据。检查配套 Watch 的 WKCompanionAppBundleIdentifier。更改应用标识时同步调整工程配置、App Group、共享存储和 UI 测试。构建检查不注册账号资源，不会上传商店。

详见[验收清单](../docs/V1.5.md)。
