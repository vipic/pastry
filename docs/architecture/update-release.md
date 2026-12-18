# 更新与发布架构

> 源码核对：2026-09-03，基线 `a5691d8`。静态核对；本次未创建、安装或发布正式制品。

## 职责与入口

发布链把源码转成签名 App / DMG；应用内更新链获取 Release、下载 DMG、验证候选并替换当前 App。两条链通过版本、bundle ID 和签名身份连接，不应混用开发版与正式版身份。

源码入口：[UpdateChecker](../../Sources/Pastry/Utils/UpdateChecker.swift)、[UpdateInstallScriptBuilder](../../Sources/Pastry/Utils/UpdateInstallScriptBuilder.swift)、[AppDelegate](../../Sources/Pastry/PastryApp.swift)、[release.sh](../../release.sh)、[正式制品检查](../../scripts/verify_release.sh)、[DMG 冒烟](../../scripts/release_smoke.sh)。操作前置条件与命令见[发布流程](../RELEASE.md)。

## 更新数据流

1. `checkOutcome` 区分 skipped、failed、upToDate 和 updateAvailable。正式版正常启动时由 `UpdateSession` 静默检查，距上次成功检查不足 24 小时则跳过。开发版、发布烟测和显式后台启动不发起启动检查。`MenuBarManager` 在初始化、语言切换及检查完成时比较缓存版本与当前版本，决定是否显示圆点和「发现新版本」。失败保留上次成功结果，启动检查不打开窗口或下载。
2. 从 GitHub 获取近期 Release，缓存说明并比较版本；新版本必须有 DMG asset，不能把“没有 DMG”当成已是最新。仅成功检查推进缓存。正式版菜单栏和通用设置显式打开同一个 `UpdateSession` 窗口并强制检查（若启动请求尚未完成则共用该请求），开发版停用正式更新；失败时显示原因和手动下载入口，已是最新时从本次成功检查写入的 `cachedReleaseNotes()` 读取最新发布说明，内容为空则隐藏说明区，不提供安装按钮；有新版时展示说明，确认后才下载。更新说明正文固定为 140 pt，超出时在标题下方滚动。下载和安装准备期间复用同一滚动区。说明与按钮之间预留 32 pt，下载进度条居中叠放，百分比与操作按钮同行。关窗取消会话，取消的下载不进入安装。
3. `StreamingDownloadDelegate` 经 ephemeral URLSession 将 HTTPS 数据流写入独占创建的 `0600` 随机临时文件，按预计大小计算进度并执行字节上限。[UpdateIntegrity](../../Sources/Pastry/Utils/UpdateIntegrity.swift) 比对 GitHub Release 的同名 `.sha256`、文件名及大小，不匹配即删除下载并停止。此下载器不是预览模块的 `BoundedRemoteResourceLoader`。
4. `applyUpdate` 用 `mkdtemp` 创建每次安装独立的 `0700` 临时目录，移入 DMG 后预检候选 App 签名，拒绝签名验证失败或 ad-hoc 包。预检或 helper 启动失败时由当前进程清理；成功交接后由 helper 的 EXIT trap 清理暂存文件和目录。
5. `UpdateInstallScriptBuilder` 对外部路径做 shell quoting、限制版本字符串。生成的脚本直接作为参数交给 `/bin/bash`，不用临时脚本文件，不继承调用方的 shell 初始化环境；helper 在退出后再次挂载，检查正式 bundle ID、预期版本、签名和身份连续性。读不到旧 App 的 designated requirement 时直接拒绝更新（fail-closed），不退化为「只校验签名有效性」。
6. helper 先移动旧 App 为备份，再复制候选；复制失败或安装后版本错误时执行恢复路径。成功后删除备份、卸载 DMG 并重启 App。DMG 卸载失败（卷被 Finder/Spotlight 占用）不中断重启，属于尽力而为的收尾。
7. helper 以 `umask 077` 向 `0700` 的应用数据目录写入日志和错误文件；AppDelegate 下次启动不跟随符号链接读取错误文件，最多读取 2 KiB 并展示。

## 发布链与不变量

- `mise run release -- <版本>` 经参数包装进入 `release.sh`；`publish` 只校验当前提交已有的 `manifest.json` 和制品摘要，上传验收过的 DMG 和校验文件，不重建。
- 正式制品生成前运行 `mise run check`，然后注入版本、编译、组装、签名、打包，并挂载最终 DMG 执行首次启动冒烟。布局直接写入可写卷，背景引用保留卷和文件标识，移除构建目录和原始镜像依赖，写入前核对解析结果，不创建 Finder 窗口；正式 bundle 通过 `open -g` 在后台启动；`release_smoke` 上下文禁止自动展示引导和更新错误窗口，避免发布链切换当前工作空间。
- 开发 bundle ID 为 `com.nekutai.pastry.dev`，正式版为 `com.nekutai.pastry`；证书默认 `Nekutai`，可显式配置自己的稳定证书。密钥不属于仓库内容。
- 发布要求 main 和干净工作区，版本 tag / Release 不静默覆盖。main 与 tag 使用原子推送；后续 Release 创建另有失败处理，不等于整个远端发布是单一事务。
- CI 运行统一检查，不持有正式签名私钥，不生成正式签名 DMG。

## 已知边界与待验证

- helper 现在要求必须读到旧 App 的 designated requirement，否则拒绝更新；代价是某些不产生 `designated =>` 输出的签名方式会让自动更新永久失败，这是显式接受的 fail-closed 取舍。
- `set -e` 下挂载、移动失败仍会直接退出：只有 DMG 卸载被显式降级为尽力而为。这类失败没有经过错误窗口，只留在 helper 日志里。
- 版本号白名单只接受 `x.y.z`（与 `release.sh` 的 tag 规则一致）。若远端出现 `v1.4.0-rc1` 这类预发布 tag，`checkOutcome` 仍会提示有更新，但 helper 会把版本回落成 `0.0.0` 并拒绝安装；发布预发布 tag 前需要先处理这条链路。
- 当前制品没有 notarization；签名校验不等于系统公证。
- 随机暂存路径防止固定路径碰撞，不提供同一 UID 之间的隔离。不可捕获的强制终止可能留下暂存目录；按真实签名和磁盘权限的多进程更新仍需验收。

## 验证

[UpdateCheckerTests](../../Tests/PastryTests/UpdateCheckerTests.swift)、[UpdateInstallScriptBuilderTests](../../Tests/PastryTests/UpdateInstallScriptBuilderTests.swift)、[SigningConfigurationTests](../../Tests/PastryTests/SigningConfigurationTests.swift) 分别覆盖版本判断、隔离更新 helper 的替换与失败回滚、打包 plist 配置；[发布门禁行为测试](../../Tests/Scripts/release_gate_test.sh) 验证实际选择的签名参数、拒绝 ad-hoc，以及检查失败后不会推送或创建发布。单测替代挂载、签名和启动命令，不验证真实证书或 DMG；网络和最终制品测试按[测试说明](../TESTING.md)显式执行。
