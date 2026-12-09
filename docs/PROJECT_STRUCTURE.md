# 项目结构

本文档按当前仓库内容说明 Pastry 各目录与文件的职责。`.build/`、`dist/`、`.local/` 等本机生成目录不属于源码，统一列在文末。

```text
Pastry/
├── .github/
│   └── workflows/
│       ├── tests.yml                 # CI：文档、shell、设计 token、测试、覆盖率和 release 编译
│       └── release-build-verification.yml # 手动验证 release 构建，不生成正式 DMG
│
├── Resources/
│   ├── AppIcon.icns                  # 打包进 App Bundle 的正式应用图标
│   ├── Copy.aiff                     # 复制提示音
│   ├── Paste.aiff                    # 粘贴提示音
│   ├── dmg-background.png            # DMG 普通分辨率背景
│   └── dmg-background@2x.png         # DMG Retina 背景
│
├── Sources/
│   ├── CSQLCipher/
│   │   ├── libsqlcipher.a            # vendored SQLite 兼容静态库（含 FTS5）
│   │   └── include/
│   │       ├── module.modulemap      # SwiftPM C 模块定义
│   │       ├── shim.c                # C 模块最小编译单元
│   │       ├── shim.h                # SQLite C API 模块入口
│   │       ├── sqlite3.h             # SQLite 主头文件
│   │       ├── sqlite3ext.h          # SQLite 扩展接口
│   │       └── sqlite_cfg.h          # 静态库构建配置头文件
│   │
│   ├── Pastry/
│       ├── PastryApp.swift           # @main、AppDelegate、窗口和应用生命周期
│       │
│       ├── Core/
│       │   ├── ClipboardItem.swift           # 剪贴板记录、格式、标签和去重模型
│       │   ├── ClipboardMonitor.swift        # NSPasteboard 轮询、去重和来源识别
│       │   ├── ClipboardMonitorReaders.swift # 文本、URL、RTF、HTML、图片和文件读取器
│       │   ├── FileLocationResolver.swift    # 文件书签创建、移动后解析与存在性检查
│       │   └── ImageCacheManager.swift       # 图片缩略图、原图映射和缓存清理
│       │
│       ├── Generated/
│       │   └── Version.generated.swift       # release.sh 写入的构建版本占位文件
│       │
│       ├── Persistence/
│       │   ├── DatabaseManager.swift         # SQLite CRUD、FTS5、统计和保留清理
│       │   └── StoreManager.swift            # SwiftUI 主状态、搜索、筛选和删除桥接
│       │
│       ├── Resources/
│       │   ├── Localizable.xcstrings         # 界面本地化字符串
│       │   └── placeholder-icon.png          # 来源应用图标占位图
│       │
│       ├── Settings/
│       │   ├── SettingsSceneView.swift       # 设置窗口、侧边栏和页签路由
│       │   ├── SettingsGeneralTab.swift      # 语言、启动、托盘、点击和历史设置
│       │   ├── SettingsAppleIntelligenceTab.swift # 苹果智能总开关、全局模型状态与语义索引
│       │   ├── SettingsShortcutTab.swift     # 全局快捷键录制和清除
│       │   ├── SettingsSecurityTab.swift     # 网络、诊断、授权和排除应用
│       │   ├── SettingsAboutTab.swift        # 作者、版权、源码和许可
│       │   ├── SettingsChrome.swift          # PastryPalette 和设置卡片外观
│       │   └── SettingsControls.swift        # 设置页复用按钮、开关和行布局
│       │
│       ├── UI/
│       │   ├── OverlayPanelManager.swift     # 全屏透明 NSPanel 与粘贴生命周期
│       │   ├── OverlayView.swift             # 主面板、双侧边布局、工具栏、搜索和多选
│       │   ├── OverlayKeyboardRouter.swift   # 面板键盘事件路由
│       │   ├── OverlayInteractionModel.swift # 点击、滚动和选中目标决策
│       │   ├── OverlayEmptyStateModel.swift  # 空历史和无结果状态模型
│       │   ├── OnboardingFlow.swift          # 首次启动引导状态机
│       │   ├── OnboardingView.swift          # 首次启动引导界面
│       │   ├── ClipboardCardView.swift       # 完整卡片与紧凑条目、手势、备注和拖拽入口
│       │   ├── ClipboardCardContentViews.swift # 不同格式的卡片内容视图
│       │   ├── ClipboardCardActions.swift    # 右键菜单、复制、打开、分享和删除
│       │   ├── SmartActionPanel.swift        # 智能操作选择、草稿编辑及日历/邮件执行
│       │   ├── MultiSmartActionPanel.swift   # 多选内容的动态智能操作与批量草稿确认
│       │   ├── ClipboardDisplayMode.swift    # 卡片展示类型判定
│       │   ├── ClipboardItemPreviewBuilder.swift # Quick Look/文本预览内容构建
│       │   ├── FilePreviewContent.swift      # 单文件、多文件和缺失文件预览
│       │   ├── LinkPreviewLoader.swift       # 网页标题、描述和预览图抓取
│       │   ├── RemoteThumbnail.swift         # 远程缩略图渲染
│       │   ├── FilterPopoverContent.swift    # 来源、类型、时间等筛选弹窗
│       │   ├── SelectionState.swift          # 单选、散选和区间选择状态机
│       │   ├── CardPreviewAnchorRegistry.swift # 卡片预览锚点注册
│       │   ├── ConfirmationOverlay.swift     # 删除等危险操作确认界面
│       │   ├── GlassBackground.swift         # NSVisualEffectView 托盘背景
│       │   ├── HistoryRetentionSettingsView.swift # 历史容量和保留周期界面
│       │   ├── HotkeyRecorder.swift          # 快捷键捕获控件
│       │   ├── MenuBarManager.swift          # 菜单栏图标和入口
│       │   ├── MenuBarMenuFactory.swift      # 可测试的菜单结构构造器
│       │   ├── QuickLookPreviewHelper.swift  # 系统 Quick Look 调用
│       │   ├── RightClickDetector.swift      # SwiftUI/AppKit 右键桥接
│       │   ├── SearchFieldAutofillSuppressor.swift # 搜索框输入辅助抑制
│       │   ├── AccessibilityPermissionRowModel.swift # 授权状态展示模型
│       │   ├── AppIconImageView.swift        # 应用图标 SwiftUI 组件
│       │   ├── AboutView.swift               # 独立帮助窗口内容
│       │   ├── UpdateSession.swift           # 手动检查、确认和关窗取消
│       │   ├── UpdateView.swift              # 独立更新窗口
│       │   └── UIConstants.swift             # 尺寸、圆角、字号和动效 token
│       │
│       └── Utils/
│           ├── Constants.swift               # UserDefaults key、通知名和通用常量
│           ├── L10n.swift                    # 本地化读取和格式化
│           ├── AppDirectories.swift          # 数据、缓存和日志目录
│           ├── AppVersionInfo.swift          # 生成版本与 Bundle 版本组合
│           ├── AppIconProvider.swift         # 来源应用图标和主题色
│           ├── AccessibilityIdentifiers.swift # UI 自动化稳定标识
│           ├── AccessibilityPermissionChecker.swift # 辅助功能授权查询和请求
│           ├── GlobalHotkeyManager.swift     # Carbon 全局快捷键
│           ├── LaunchAtLoginManager.swift    # 登录时启动管理
│           ├── HistoryRetentionPolicy.swift  # 历史容量与保留周期规则
│           ├── NetworkAccessPolicy.swift     # HTTPS、内网和响应大小安全策略
│           ├── RemoteImageLoader.swift       # 远程图片下载和内存缓存
│           ├── PreviewImageDecoder.swift     # 卡片缩略图降采样与解码成本
│           ├── BoundedRemoteResourceLoader.swift # 重定向与流式响应安全检查
│           ├── PasteboardWriter.swift        # 各格式写回系统剪贴板
│           ├── DragPayloadBuilder.swift      # 单选和多选拖拽载荷
│           ├── SoundFeedback.swift           # 复制、粘贴和无效操作声音
│           ├── DeveloperDiagnostics.swift    # runtime、perf 和 usage 诊断日志
│           ├── UpdateChecker.swift           # GitHub Release 查询、比较和下载
│           ├── UpdateInstallScriptBuilder.swift # 更新安装 helper 脚本生成
│           ├── LocalNaturalLanguageSearch.swift # Foundation Models 设备端搜索意图解析
│           ├── LocalSemanticSearch.swift        # 语义标签、句向量召回与候选重排
│           ├── LocalSmartActions.swift          # 设备端总结、改写、翻译、日历和邮件草稿生成
│           ├── MultiSmartActions.swift          # 多选类型判定、输入编排与批量智能处理
│           ├── ImageSmartAnalyzer.swift         # Vision OCR/条码识别与设备端图片描述
│           └── Watchdog.swift                # 主线程卡死检测、采样和恢复
│   └── PastryReleaseSmoke/
│       └── main.swift                         # 正式 DMG 首次启动验收器
│
├── Tests/
│   └── PastryTests/
│       ├── AccessibilityPermissionCheckerTests.swift # 授权查询和提示
│       ├── AppDirectoriesTests.swift                  # 应用目录计算和创建
│       ├── AppIconProviderTests.swift                 # 图标、主题色和缓存
│       ├── AppVersionInfoTests.swift                  # 版本信息降级逻辑
│       ├── ClipboardItemTests.swift                   # 模型、格式和去重 key
│       ├── ClipboardItemPreviewBuilderTests.swift     # 文件和文本预览构建
│       ├── ClipboardMonitorTests.swift                # 剪贴板读取、过滤和去重
│       ├── ClipboardSearchTests.swift                 # 内容、备注和应用名搜索
│       ├── ConstantsTests.swift                       # 默认值和配置 key
│       ├── DatabaseManagerTests.swift                 # SQLite、CRUD、FTS 和旧库迁移
│       ├── DeveloperDiagnosticsTests.swift            # 日志、脱敏和轮转
│       ├── DisplayModeTests.swift                     # 卡片展示模式
│       ├── DragPayloadBuilderTests.swift              # 文本、URL 和文件载荷
│       ├── FTSQueryBuilderTests.swift                 # FTS5 查询转义
│       ├── FilePreviewTests.swift                     # 文件预览和多文件行为
│       ├── HistoryPerformanceTests.swift              # 可选的隔离历史数据库基准
│       ├── HotkeyUtilsTests.swift                     # 修饰键转换、匹配和配置更新
│       ├── ImageCacheManagerTests.swift               # 图片缓存和淘汰
│       ├── L10nTests.swift                            # 本地化 key 和降级
│       ├── LaunchAtLoginManagerTests.swift            # 登录启动封装
│       ├── LinkPreviewLoaderTests.swift               # 网页元数据和图片选择
│       ├── MultiSmartActionTests.swift                # 多选智能操作类型与动作矩阵
│       ├── NetworkAccessPolicyTests.swift             # 内网、IPv4 和响应限制
│       ├── OnboardingFlowTests.swift                  # 引导状态机和激活交接
│       ├── OverlayInteractionModelTests.swift         # 点击、滚动和修饰键交互
│       ├── OverlayPanelManagerTests.swift             # 面板配置和辅助逻辑
│       ├── PasteboardWriterTests.swift                # 独立 pasteboard 写回
│       ├── BoundedRemoteResourceLoaderTests.swift    # 重定向与流式响应限制
│       ├── SelectionStateTests.swift                  # 多选和区间选择
│       ├── SigningConfigurationTests.swift            # 打包 plist 的验证码 AutoFill 配置
│       ├── StoreManagerTests.swift                    # 搜索、筛选、收藏、删除和自然语言搜索意图
│       ├── UpdateCheckerTests.swift                   # 版本比较和下载验证
│       └── UpdateInstallScriptBuilderTests.swift      # 安装脚本安全性
│
├── docs/
│   ├── DEVELOPMENT.md                 # 开发、签名、部署和 mise
│   ├── TESTING.md                     # 单测、覆盖率、快照、冒烟和性能
│   ├── RELEASE.md                     # DMG、GitHub Release 和更新排查
│   ├── DIAGNOSTICS.md                 # 应用及本地命令日志说明
│   ├── PRODUCT.md                     # 当前产品行为与验收场景
│   ├── PROJECT_STRUCTURE.md           # 本文件：完整项目树和职责说明
│   ├── design-tokens.html             # UI token 可视化参考
│   ├── architecture/
│   │   ├── README.md                   # 架构模块索引与渐进阅读入口
│   │   ├── clipboard-history.md        # 剪贴板采集、存储、搜索与保留架构
│   │   ├── overlay.md                  # 浮层、键盘、选择和拖拽架构
│   │   ├── previews-network.md         # 预览、缓存和网络安全边界
│   │   ├── settings-system.md          # 设置、引导和系统集成
│   │   └── update-release.md           # 更新、安装和发布链路
│   ├── adr/
│   │   ├── README.md                         # 决策索引和维护约定
│   │   ├── 001-sqlite-over-coredata.md       # SQLite/SQLCipher 架构决策
│   │   ├── 002-nspanel-over-swiftui-window.md # NSPanel 架构决策
│   │   └── 003-vendored-sqlite-engine.md      # vendored SQLite 兼容引擎决策
│   └── screenshots/
│       ├── icon.png                   # README 应用图标
│       └── showcase.png               # README 主界面截图
│
├── scripts/
│   ├── bench.sh                       # 性能基准和 perf.log 报告
│   ├── smoke.sh                       # 部署、填充样本、唤起和截图
│   ├── populate_clipboard.sh          # 写入各格式剪贴板测试样本
│   ├── pbwrite.swift                  # NSPasteboard 测试写入工具源码
│   ├── diagnostics.sh                 # 查看应用和命令日志
│   ├── check_docs.swift                # 离线文档链接、仓库边界与索引校验
│   ├── check_shell.sh                 # 全部 shell 语法检查
│   ├── check_coverage.sh              # Swift 关键业务覆盖率门禁
│   ├── coverage_gate.mjs               # 覆盖率数据校验与门槛判定
│   ├── coverage-policy.json            # 逐文件业务与安全覆盖率下限
│   ├── check_design_tokens.sh         # UI token 防回潮检查
│   ├── next_version.sh                # Conventional Commits → SemVer
│   ├── verify_release.sh              # 正式 App 结构、版本和签名检查
│   ├── release_smoke.sh               # 挂载、复制并首次启动正式 DMG
│   ├── layout_dmg.m                    # 在最终可写卷生成布局，不打开 Finder
│   ├── lib/
│   │   ├── command_log.sh             # deploy/release 命令耗时日志
│   │   └── signing.sh                 # 稳定签名身份与签名调用
│   └── tasks/
│       ├── release.sh                 # mise release 参数检查和转发
│       ├── release-auto.sh            # mise 自动版本发布包装
│       └── publish.sh                 # mise GitHub 发布包装
│
├── deploy.sh                          # Debug 编译、签名并启动开发版
├── release.sh                         # 测试、Release 编译、签名和 DMG 发布
├── mise.toml                          # mise 唯一任务定义入口
├── Package.swift                      # SwiftPM Target、资源和链接配置
├── README.md                          # 面向普通用户的功能和安装说明
├── AGENTS.md                          # Agent 工作约束、知识入口和验证要求
├── LICENSE                            # MIT 许可证
└── .gitignore                         # 构建、日志、IDE 和临时文件忽略规则
```

## 生成目录

以下目录不会提交到 Git，通常不应手工编辑：

```text
.build/             # SwiftPM 编译缓存、二进制和测试产物
.swiftpm/           # SwiftPM 本机配置
dist/               # DMG、冒烟截图和发布产物
.local/             # 本地命令日志和临时开发工具
.release_staging/   # release.sh 组装 App 与 DMG 的临时目录
*.app / *.dmg       # 本机应用包和磁盘镜像产物
```

## 主要依赖关系

```text
README / docs
      │
mise.toml ──→ deploy.sh
      ├─────→ scripts/tasks ──→ release.sh
      └─────→ scripts/* 检查、测试和诊断工具

PastryApp
   ├── Core           剪贴板采集与数据模型
   ├── Persistence    SQLite 存储、搜索和状态层
   ├── UI             面板、卡片、预览和交互
   ├── Settings       设置窗口
   └── Utils          热键、网络、更新和日志等基础能力
```
