# Testing Commands

Pastry 的测试命令分成三类：日常开发、UI/人工验证、发布验证。最常用的是第一组。

## 日常开发

改完代码后优先跑这一组：

```bash
mise run check
```

`check` 顺序执行文档校验、shell 语法、DMG 布局工具编译检查、设计 token、发布与覆盖率门禁行为测试、带覆盖率测试、覆盖率门禁和 release 编译。各项也可单独运行：

- `mise run test:coverage`：运行全部单元测试并生成 coverage 数据。
- `mise run coverage`：验证关键业务与安全逻辑的逐文件行覆盖率门禁。必须紧跟 coverage 测试运行，之后如果又跑了普通 build/test，coverage 数据可能会过期。
- `mise run build:release`：确认 release 编译可过。

只想快速跑单测时：

```bash
mise run test
```

按测试类过滤：

```bash
mise run test -- --filter StoreManagerTests
mise run test -- --filter LocalNaturalLanguageSearchTests
mise run test -- --filter UpdateCheckerTests
mise run test -- --filter SelectionStateTests
mise run test -- --filter OverlayInteractionModelTests
```

`StoreManagerTests` 同时覆盖设备端自然语言搜索意图到关键词、来源、类型、日期和收藏等既有筛选条件的映射；测试使用注入解释器，不调用真实系统模型。`LocalNaturalLanguageSearchTests` 覆盖模型生成条件的确定性校验、常见相对日期解析和硬条件匹配；`SemanticSearchFusionTests` 覆盖多路召回排序融合。Foundation Models 的生成结果不作为单元测试依赖，真实设备模型输出需通过人工使用观察。`DatabaseManagerTests` 覆盖语义索引生命周期、失效文件记录清理、保留策略和历史删除后的级联清理。

### 交互与载荷防回归（建议改相关代码时跑）

```bash
mise run test -- --filter SelectionStateTests
mise run test -- --filter OverlayInteractionModelTests
mise run test -- --filter DragPayloadBuilderTests
mise run test -- --filter UpdateInstallScriptBuilderTests
mise run test -- --filter AppIconProviderTests
```

| 测试类 | 覆盖场景 |
|--------|----------|
| `SelectionStateTests` | 键盘/鼠标选择、⌘ toggle、⇧ 区间、边界 |
| `OverlayInteractionModelTests` | 修饰键合并、空白 clear 约定、侧轮微调限幅、普通滚轮加速映射、输入轴优先级与连续像素滚动、⌘ 角标 |
| `DragPayloadBuilderTests` | 多选文本/链接/文件载荷、http→https、混选链接规则 |
| `UpdateInstallScriptBuilderTests` | 从参数执行生成的更新 helper：签名与版本拒绝、回滚、暂存目录清理、日志权限、卸载失败后仍请求启动（不启动应用） |
| `AppDirectoriesTests` | 私有目录和文件权限、拒绝符号链接、不同更新使用独立暂存目录 |
| `ClipboardItemTests` | SourceFormat 迁移、segments、身份 |
| `AppIconProviderTests` | 含 `cachedIcon` 首帧缓存命中 |
| `NetworkAccessPolicyTests` | 远程 URL / 短格式与十进制 IPv4 / `.local` / 重定向 / Content-Length |
| `DisplayModeTests` | 卡片展示类型：text/link/file/missing/mixedMedia |
| `FTSQueryBuilderTests` | FTS5 MATCH 引号转义与多词 AND |
| `BoundedRemoteResourceLoaderTests` | 预览下载重定向、响应和流式字节上限 |
| `PasteboardWriterTests` | 独立 pasteboard 写回（非 general） |
| `ClipboardSearchTests` | `filtered(by:)` content / linkTitle / favoriteNote / appName |

`FilePreviewTests` 的文件存在性、URL 识别与多文件判断直接调用卡片的生产属性，文本拼接调用 `DragPayloadBuilder`；不求值 SwiftUI `body`，不复制测试专用算法。文件标签的字面排版和文本统计副本不纳入单测。

不为授权提示行、空状态图标、固定文案等纯展示映射编写单测；保留偏好迁移、筛选与选择状态、数据保留策略及安全边界测试。CI 工作流由配置审阅确认，发布失败阻断通过 `mise run test:release-gate` 执行行为验证。

**不适合单测（靠 smoke / 人工）**：SwiftUI 视图手势树、NSPanel 层级、真系统剪贴板、真辅助功能弹窗、Live 网络抓取。

剪贴板单元测试必须使用独立实例，不能读写 `NSPasteboard.general`：

```swift
let pasteboard = NSPasteboard.withUniqueName()
```

真实通用剪贴板会触发后台运行的 Pastry 监听器、播放提示音并污染用户当前内容，只能由明确标注的 smoke 或人工流程使用。

## 文档检查

```bash
mise run docs:check
```

使用系统 Swift / Foundation，不引入第三方包、不联网，也不写项目文件。每次先运行内存自测，再检查 README、AGENTS 与 docs 下 Markdown 的内联文件链接、仓库边界、模块/ADR 索引和读取入口。示例代码块不参与检查；不支持完整 Markdown 语法，不检查网页可达性、标题锚点或内容是否符合源码。文档语义仍需对照源码与测试审阅。

## 脚本语法检查

CI 和 `mise run lint:scripts` 共用同一个检查入口：

```bash
mise run lint:scripts
```

新增或移动 shell 脚本时，同步 `scripts/check_shell.sh` 的清单。

## Coverage

生成并查看 coverage：

```bash
mise run test:coverage
mise run coverage
```

`mise run coverage` 按 [coverage-policy.json](../scripts/coverage-policy.json) 对可独立测试的核心模型、读取器、数据库、状态逻辑与网络安全边界逐文件设下限。UI 渲染、系统权限和设备模型适配不纳入统一全仓百分比；不因门禁为图标、文案或固定布局凑断言。阈值基于现有有效行为测试留出小幅余量，新增或变更业务逻辑时仍需审阅正常、失败与边界场景，达到百分比不代表测试充分。

受控文件缺失、零有效行、损坏数据或任一文件低于阈值均会阻断 `check`。`mise run test:coverage-gate` 离线验证这些失败分支。增删受控模块应同步审阅策略，不能为通过检查擅自降低门槛或移出名单。下载器使用注入 URLProtocol 验证真实 URLSession 委托链的成功、声明/流式超限和错误完成；初始私网 URL 与重定向拦截独立验证，不依赖公网服务。

覆盖率脚本兼容 SwiftPM 的 `debug` 目录和新版构建布局 `out/Products/Debug`。

## Network-Dependent Tests

更新下载相关的真实网络测试默认跳过。需要显式开启：

```bash
mise run test:network
```

这类测试依赖网络和远端响应，不适合作为每次本地必跑项。

## UI / Smoke

本机冒烟检查会部署开发版、填充剪贴板样本、尝试唤出面板并保存截图：

```bash
mise run smoke
```

常用参数：

```bash
mise run smoke -- --skip-deploy
mise run smoke -- --skip-populate
mise run smoke -- --skip-hotkey
```

产物位置：

```text
dist/smoke/<timestamp>/
```

`mise run smoke` 会自动检查 Pastry 进程、截图文件、截图尺寸，以及唤起前后画面是否发生变化。关键检查失败时脚本会以非 0 退出；通过后仍保留人工验证清单，用来确认卡片内容、右键菜单和菜单栏行为。

只填充剪贴板样本：

```bash
mise run populate
```

注意：`mise run populate` 会写系统剪贴板；Pastry 运行中会捕获这些样本。文本、URL、HTML、RTF 和文件样本只需系统工具；生成图片样本还需要 Python Pillow（`python3 -m pip install Pillow`）。

## Performance Checks

跑一次本机性能基准：

```bash
mise run bench
```

保存或对比基线：

```bash
mise run bench -- --baseline
mise run bench -- --diff
```

单独测量 500 / 1,000 / 5,000 条合成历史的写入、最近列表加载、关键词搜索和 100 条文本批量读取及历史更新 p95，并测试独立剪贴板与图片缓存：

```bash
PASTRY_HISTORY_BENCHMARK=1 mise run test -- -c release -Xswiftc -Osize --filter HistoryPerformanceTests
```

基准只使用隔离临时数据库、临时图片目录和独立剪贴板，常规 check 默认跳过。搜索测量高命中词的数据库查询与内存合并，批量粘贴测量完整正文读取、事务提交与内存更新，不含系统投递。资源基准报告 1,000 次无变化查询的平均微秒数、20 次合成 4K PNG 保存的 p95，以及保存前后测试进程的常驻内存历史峰值（MiB）。峰值包括测试框架和样本生成，不能推算应用空闲 CPU、能耗或单次图片分配量。

对比旧版每次复制刷统计的路径时，在旧版本运行同一用例并额外设 `PASTRY_BENCH_INCLUDE_STATS=1`。历史数据库结果不含保留批次、系统剪贴板读取、队列等待或 SwiftUI 渲染，不能代替真实操作时的主线程阻塞、复制到卡片显示和滚动内存峰值。

从性能日志生成 p50/p95/p99：

```bash
mise run bench -- --report
mise run bench -- --report-dev
```

`--report` 读取正式版的 `~/Library/Logs/Pastry/perf.log`，`--report-dev` 读取 `~/Library/Logs/Pastry Dev/perf.log`。日常调试使用 `mise run deploy`，避免开发操作污染正式版数据。开发诊断默认关闭，可在设置 → Security → Privacy 打开「开发诊断记录」，同时写入：

- `perf.log`：面板打开 / 粘贴计时及 `normal`、`development`、`release_smoke` 上下文
- `usage.json`：功能累计次数、起始时间，以及按 UTC 日期和运行上下文拆分的次数
- `runtime.jsonl`：按会话和运行上下文记录启动、数据库、热键、面板、粘贴、更新与 watchdog 等结构化事件

`runtime.jsonl` 达到 5 MB 后自动轮转，最多保留当前文件和三个历史文件。正式 DMG 烟测显式标记为 `release_smoke`；日志不会记录剪贴板内容、搜索词、完整 URL 或模型输入输出。查看最近日志：

```bash
mise run logs:app -- "Pastry Dev" 80
mise run logs
```

完整说明见 [DIAGNOSTICS.md](DIAGNOSTICS.md)。

或在手动启动二进制时使用：

```bash
PASTRY_DIAGNOSTICS=1 .build/release/Pastry
# 兼容旧环境变量
PASTRY_PERF_LOG=1 .build/release/Pastry
```

## Deploy And Release

开发版部署到 `~/Applications/Pastry Dev.app`：

```bash
mise run deploy
```

生产 DMG：

```bash
mise run release -- 1.2.3
```

仅为验收当前未提交修改而放宽脏工作区检查：

```bash
mise run release -- 1.2.3 --allow-dirty
```

发布到 GitHub Release：

```bash
mise run release -- 1.2.3 --publish
```

`release.sh` 会执行测试、release 构建、签名、DMG 打包和烟测。`--publish` 还会推 tag 并创建 GitHub Release。
两种模式都会在 `.local/logs/release/` 或 `.local/logs/publish/` 保存完整命令输出、阶段耗时和退出码：

```bash
mise run logs:release
mise run logs:publish -- --full
```

## CI Commands

`.github/workflows/tests.yml` 当前执行：

```bash
mise run check
```

`.github/workflows/release-build-verification.yml` 手动触发，核心命令：

```bash
mise run check
```

CI 只验证源码、测试与 release 编译，不持有稳定签名私钥，也不上传正式 DMG。

## Recommended Checklist

日常小改：

```bash
mise run check
```

涉及 UI 卡片：

```bash
mise run test:coverage
mise run coverage
mise run smoke
```

发布前：

```bash
mise run check
mise run smoke
```
