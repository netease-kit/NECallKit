## [4.8.9] - 2026-11-25
### Added
- 新增 UTS 专用 `NECallRenderConfig` 和桥接 `NECallKitBridge.setRenderConfig`，配置 `NECallLayout` 的渲染模式及头像、背景、昵称、呼叫提示、摄像头关闭提示显隐；不加入标准 `NECallUIConfig` 或 bridge.init 参数，不控制默认 Native `CallMainPage`。
- `NECallKitBridge.switchView()` 支持互换当前 `NECallLayout` 嵌入视频布局的大、小窗，保留默认点击小窗切换行为。

### Compatibility
- 兼容 `@nertc/nertc_sdk` 5.9.15 版本。

## [4.8.8] - 2026-10-18
### Compatibility
- 兼容 `@yunxin/callkit` 4.8.8。
- 兼容 `@nertc/nertc_sdk` 5.9.11 版本。
- 兼容 `@nimsdk/base` 10.9.90 版本。

## [4.8.5] - 2026.07.28
### Fixed
- 修复 HarmonyOS 通话页、小窗、来电横幅和音视频切换状态异常的问题。

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.11 版本
- 兼容 "@nimsdk/base" 10.9.90 版本

## [4.8.2] - 2026.07.17
### Added
- 新增撤销麦克风或摄像头权限后，被呼页面展示权限设置引导。
- 权限引导弹窗的“我知道了”和“前往设置”操作均会结束当前呼叫；“前往设置”会在挂断后跳转系统设置。

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.11 版本
- 兼容 "@nimsdk/base" 10.9.50 版本

## [4.8.0] - 2026.06.30
### Added
- CallKit 鸿蒙端支持系统级悬浮窗，新增接口：
  - `NECallUIConfig.enableFloatingWindow`
  - `NECallUIConfig.enableFloatingWindowOutOfApp`
  - `NECallUIConfig.audioFloatWindowPage`
  - `INECallUI.enableFloatingWindow(enable: boolean)`
  - `INECallUI.enableFloatingWindowOutOfApp(enable: boolean)`
- 支持自定义接听背景图，新增接口：
  - `NECallUIIncomingBackgroundSource`
  - `NECallUIDynamicConfig.incomingCallBackground`
  - `INECallUI.setDynamicUIConfig(config?: NECallUIDynamicConfig | null)`

## [4.4.6] - 2026.04.21
### Added
- ohos NEInviteInfo对齐android

## [4.4.0] - 2026.04.01
### Added
- 新增群呼（多人音视频通话）功能
  - `INECallUI.groupCall()` 发起群呼，选择多个联系人（最多 10 人）一键呼叫
  - `INECallUI.joinGroupCall()` 主动加入已存在的群呼
  - `GroupCallLaunchPage` 群呼发起/邀请页面
  - 支持被叫接听或拒绝来电邀请
  - 多人视频画面以宫格形式展示，支持点击放大
  - 音视频控制：麦克风开关、摄像头开关、扬声器切换
  - 主叫端显示成员拒绝/占线/超时等状态提示

### Changed
- 最低 API 级别从 12 升级到 13

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.15 版本
- 兼容 "@nimsdk/base" 10.9.50 版本

## [4.0.3] - 2026.01.06
### Changed
- RTC版本和callkit保持一致

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.11 版本
- 兼容 "@nimsdk/base" 10.9.50 版本


## [4.0.2] - 2026.01.06
### Changed
- 兼容最低鸿蒙API版本为12

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.15 版本
- 兼容 "@nimsdk/base" 10.9.50 版本

## [4.0.1] - 2025.12.29
### Changed
- 删除没用的依赖

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.11 版本
- 兼容 "@nimsdk/base" 10.9.50 版本

## [4.0.0] - 2025.12.29
### Added
云信呼叫组件UI套件首次发布，主要功能有： 
- 音频通话
    - 支持一对一音频通话
    - 支持扬声器/听筒切换
    - 支持静音功能

- 视频通话
    - 支持一对一视频通话
    - 支持前后摄像头切换
    - 支持本地/远程画面切换
    - 支持虚拟背景

- 通话管理
    - 呼叫超时处理
    - 通话状态管理
    - 通话时长显示

- UI 功能
    - 全屏通话界面
    - 通话状态提示
    - Toast 提示

### Compatibility
- 兼容 "@nertc/nertc_sdk" 5.9.11 版本
- 兼容 "@nimsdk/base" 10.9.50 版本
