# 设置与系统集成架构

> 源码核对：2026-09-03，基线 `a5691d8`。静态核对；系统授权、登录启动和窗口交接仍需真实 macOS 验收。

## 职责与入口

本模块连接应用生命周期、菜单栏、首次引导、设置存储和 macOS 服务。剪贴板历史、浮层交互及更新分别由相邻模块负责。

源码入口：[PastryApp / AppDelegate](../../Sources/Pastry/PastryApp.swift)、[SettingsSceneView](../../Sources/Pastry/Settings/SettingsSceneView.swift)、[OnboardingFlow](../../Sources/Pastry/UI/OnboardingFlow.swift)、[GlobalHotkeyManager](../../Sources/Pastry/Utils/GlobalHotkeyManager.swift)、[LaunchAtLoginManager](../../Sources/Pastry/Utils/LaunchAtLoginManager.swift)、[AccessibilityPermissionChecker](../../Sources/Pastry/Utils/AccessibilityPermissionChecker.swift)。

## 生命周期与设置

- `PastryApp` 启动存储层、注册 Carbon 热键与菜单栏。后台首批历史就绪后预热来源图标和浮层，引导复制检测将启动快照视为已有记录。启动基准模式仍同步等待历史查询与孤儿图片清理。
- `AppDelegate` 管理设置、帮助、更新和引导窗口；只有设置窗口（含「关于」页）打开才切为 `.regular`，失焦或最小化仍保留 Dock 和 ⌘Tab 身份；关闭后下一轮主队列确认未重开。若无可见辅助窗口，前台 Pastry 先隐藏，待应用失活且系统确认另一应用已到前台才恢复菜单栏模式；后台关窗不抢焦点，等待期间重新打开设置会取消交接。有托盘或其他辅助窗口可见时不隐藏它们，直接恢复菜单栏模式。帮助、更新、引导、剪贴板托盘及智能操作不切换应用身份。应用启动时初始化默认排除应用；后台部署和发布烟测不主动弹出更新错误与引导。
- `SettingsSceneView` 以 `@AppStorage` / UserDefaults 保存配置，按 general、shortcut、security、appleIntelligence、about 五个页签组合视图。About 页显示当前版本与构建号；通用页应用分组与菜单栏均调用 `AppDelegate.checkForUpdates()`，复用独立更新小窗。窗口复用时用 `settingsSelectTab` 通知切换目标页签。
- General 不展示统计摘要，仅纵向展示全宽的“应用”“历史记录”和“交互”分组。通用页的语言、历史条数和保留周期共用自绘下拉控件：收起时显示当前值，展开时在窗口内直接显示带轻微投影的圆角列表，列表圆角大于按钮圆角，文字居左、当前项勾选标记居右，选择后通过原绑定更新设置。卡片点击模式和托盘打开位置共用按文案定宽的分段按钮，浅色模式用白底深字、深色模式用黑底白字标记当前项。托盘位置依次为“左侧”“右侧”“底部”，点击即保存；拖动吸附只改变当前显示会话，关闭后再次打开时恢复设置位置。旧版“固定在底部”迁移为底侧，旧版“跟随记忆”迁移为当时保存的位置，迁移后移除旧模式键。左右侧边托盘固定使用紧凑列表，不再保存或展示布局开关。
- General 的“清空全部记录”始终弹出系统确认框，与托盘的删除确认偏好无关；确认后才调用存储层清空所有历史（含收藏）及系统剪贴板。
- 独立的“苹果智能”页在正文顶部显示设备端模型的全局可用状态；只有模型可用时才能开启总开关。总开关沿用原智能找回存储值，升级后保留用户选择，并同时控制设备端模型分析、语义索引回填、浮层智能找回入口和每张卡片的智能操作入口。关闭时索引状态不展示、重建入口禁用；开启后才展示索引阶段并允许重建，页面不显示已处理条数。
- 侧边栏支持按分类名称筛选；收起时详情占满窗口，不改变当前页签。原生工具栏中，收展按钮与当前分类图标、名称位于同一行，与红绿灯对齐。展开时按钮留在左侧菜单范围内，分类标题从右侧面板开始；菜单行的悬停底色弱于选中态。收展时对整行施加同一个横向位移动画，减速收尾，并尊重系统的“减少动态效果”。只有下方正文滚动，不显示滚动条。侧边栏使用显式按钮修改选择状态，避免把导航建立在旧版曾失效的 `List(selection:)` 行为上。

## 热键、引导与登录启动

`GlobalHotkeyManager` 使用 Carbon `RegisterEventHotKey`，默认 Command + Shift + V；未设置与 keyCode 0 必须区分，负值表示禁用。录制时临时注销旧键，新键与事件处理器都注册成功后才写入偏好；取消或失败时尝试恢复原配置。设置页提示注册失败，帮助页按实际注册状态展示全局快捷键。热键回调先让引导流程确认操作，再决定是否切换浮层。

引导分 welcome、shortcut、copy、permission 四步。`OnboardingPreferences` 保存完成版本；复制步骤不会自动改写系统剪贴板，用户可主动复制示例或自己的内容，也可选择“暂不复制”继续到权限步骤。复制检测以进入步骤时的记录 ID 集合作为基线，底部导航在整个流程中保持可见。点击「完成并打开面板」会在关窗后的下一轮主队列直接显示非激活浮层，不等待应用失活通知；优先沿用展示引导前记录的前台应用作为粘贴目标。点击「稍后」只关窗。

登录启动通过 `SMAppService.mainApp` 注册或注销。设置页在失败时恢复展示值并显示错误，不能仅写 UserDefaults 后假定系统状态已改变。

## 权限与隐私

- 采集剪贴板、来源快照和 Carbon 全局热键不需要 Input Monitoring 或辅助功能授权。
- `AccessibilityPermissionChecker` 区分只查询状态与主动弹窗；粘贴前请求权限，未授权时中止粘贴。用户也可以通过引导/设置明确打开系统授权页面。
- 日志不得包含剪贴板正文、搜索词、完整 URL 或密钥。文件诊断开关与系统 Unified Logging 的边界、轮转和排查命令见[诊断说明](../DIAGNOSTICS.md)，不在此重复路径清单。
- “隐私与权限”把隐私开关和排除应用管理拆为独立全宽区块；排除应用最多同时显示四行，更多项目只在区块内部滚动，“添加应用”入口固定在列表下方，避免数据增长持续推高整页；浮层标题栏的右键入口复用同一个应用选择器和排除列表。
- 颜色以 [PastryPalette](../../Sources/Pastry/Settings/SettingsChrome.swift) 为准，其他共享视觉尺寸以 [UIConstants](../../Sources/Pastry/UI/UIConstants.swift) 为准；单文件布局不升级成全局 token。设置、引导和智能操作面板的共享文字按钮以 24 点为最小高度。设置窗口（含原生工具栏中的托管标题及窗口内下拉层）继承应用外观。`AppAppearance` 在启动及通用页选择变化时设置 `NSApp.appearance`；自动模式清除覆盖以跟随系统，浅色与深色只影响本应用。动态色按角色区分背景、控件、标题、正文和辅助说明，在深色模式下保持对比度；危险操作和状态提示保留语义颜色。

## 验证与边界

重点参考 [OnboardingFlowTests](../../Tests/PastryTests/OnboardingFlowTests.swift)、[HotkeyUtilsTests](../../Tests/PastryTests/HotkeyUtilsTests.swift)、[LaunchAtLoginManagerTests](../../Tests/PastryTests/LaunchAtLoginManagerTests.swift)、[AccessibilityPermissionCheckerTests](../../Tests/PastryTests/AccessibilityPermissionCheckerTests.swift) 和 [DeveloperDiagnosticsTests](../../Tests/PastryTests/DeveloperDiagnosticsTests.swift)。

这些测试主要覆盖状态与可注入的服务接口，不能代替真实系统权限弹窗、快捷键冲突、登录项审批和多窗口激活验收。改动相关流程时按[测试说明](../TESTING.md)补做 smoke / 人工检查。
