# Pastry 发布流程

本文档记录本项目当前的本地发布流程；模块关系及自更新已知限制见[更新与发布地图](architecture/update-release.md)。项目目前没有开发者账号签名和公证，因此产物是自签名应用，不做 notarization。

## 前置条件

- macOS 26+
- Xcode Command Line Tools
- mise（统一构建与发布任务入口）
- `gh` CLI：仅 `--publish` 发布 GitHub Release 时需要
- 固定代码签名证书：默认使用作者级证书 `Nekutai`，也可通过 `CODESIGN_IDENTITY` 指定自己的自签名或开发者账号证书名

创建证书（已有同名作者证书可直接复用，多个应用可以共用同一张代码签名证书）：

```text
Keychain Access -> 证书助理 -> 创建证书
名称: Nekutai
身份类型: 自签名根
证书类型: 代码签名
```

如果证书名不是 `Nekutai`，通过环境变量覆盖：

```bash
export CODESIGN_IDENTITY="Nekutai"
```

Pastry 需要辅助功能授权，必须使用稳定代码身份。没有匹配证书或签名失败时脚本会直接停止；显式设置 `CODESIGN_IDENTITY="-"` 也会被拒绝。不要使用 ad-hoc 签名，因为每次构建都可能破坏辅助功能授权，导致用户反复重新授权。

## 版本号规则

发布命令传裸版本号：

```bash
mise run release -- 1.2.3
```

脚本内部会自动生成 Git tag `v1.2.3`。如果传入 `v1.2.3`，脚本也会先剥掉前缀 `v`，避免应用内更新检查出现 `vv1.2.3`。

## 本地构建 DMG

```bash
mise run release -- 1.2.3
```

脚本会执行：

- `mise run check`（文档、脚本、设计 token、覆盖率、测试和 release build）
- 注入 `AppVersion`
- release 编译
- 去除调试符号
- 组装 `.app`
- 固定作者级证书签名
- 打包 DMG
- 后台挂载 HFS+ 可写镜像，写入 Finder 图标视图、背景和拖放布局，不创建 Finder 窗口。背景引用使用卷内 `.background/background.png` 及其父目录的实际文件编号，不保留构建机暂存路径或原始可写镜像引用；写入前检查是否能解析到当前卷的图片
- `hdiutil verify` 与 SHA-256 校验文件
- 从 DMG 复制并在后台首次启动正式 bundle；烟测上下文不展示引导或更新错误窗口，再验证签名、版本、菜单栏激活策略和图标

产物在：

```text
dist/v1.2.3/Pastry-1.2.3.dmg
```

### DMG 背景生成提示词

背景 PNG 已随仓库提供，构建和发布不需要 Codex 或图像生成服务。历史素材使用 ImageGen 生成；替换时可使用任意图像工具，结果居中裁切后保存为 `Resources/dmg-background@2x.png`（1080×700），再缩放生成 `Resources/dmg-background.png`（540×350）。以下提示词仅作为可选的设计参考：

```text
Use case: ads-marketing
Asset type: Retina macOS DMG installer background for Pastry
Primary request: Create a polished 1080×700 landscape installer background that guides dragging the Pastry app from the left to Applications on the right.
Scene/backdrop: warm ivory and pale cream surface with an extremely subtle dotted technical grid.
Style/medium: restrained premium native macOS utility aesthetic, clean flat illustration with very soft depth.
Composition/framing: exactly two equal-size large rounded-square recessed wells, one centered around x=280 and one centered around x=800, both centered vertically around y=375; a thin muted warm-gray arrow points from the left well to the right well. Leave both wells empty for Finder icons. Keep generous clean margins and uncluttered space.
Color palette: warm white, cream, muted amber, tiny berry-purple accents.
Brand motif: a very faint abstract waffle-grid and berry-shaped watermark near the lower center, subtle enough not to compete with icons.
Constraints: no words, no letters, no labels, no app icons, no folder icons, no logos, no screenshots, no watermark signature. Do not place any object inside the two icon wells. Exact landscape aspect ratio 1080:700.
```

## 发布到 GitHub Releases

```bash
mise run publish -- 1.2.3
```

发布不重新构建。`scripts/artifact.py` 记录最终 DMG 验收前后的 SHA-256，发布时核对 `manifest.json`、Git 提交、提交数量、签名配置和版本。`--allow-dirty` 制品仅写入 `dist/previews/`，不可发布。`version:current` 与 `version:next` 不含 v；破坏性变更、feat、fix/perf 分别递增主、次、补丁版本，其余不递增。

发布模式要求：

- 当前分支是 `main`
- 工作区干净
- 当前 commit 没有不匹配的 tag
- `gh auth status` 可用

脚本会使用 annotated tag `v1.2.3`，原子推送 `main` 与 tag，再创建 GitHub Release。已有同名 tag 或 Release 时会直接停止，不覆盖资产；Release 创建失败时回滚本轮 tag。DMG 和同名 `.sha256` 会一起上传。

GitHub Release notes 由仓库脚本直接读取上一个正式标签之后的 Conventional Commits，生成应用内可直接阅读的逐条列表，不依赖 GitHub 的 PR 自动归类。面向用户的白话说明写在仓库根目录 [CHANGELOG.md](../CHANGELOG.md)：发布前把 `Unreleased` 条目挪到对应版本节。

## 发布耗时与本地日志

`release.sh` 会为每次执行创建独立日志，记录 workflow、stage、command 的开始时间、耗时和退出码，并保留构建工具的完整输出：

```text
.local/logs/release/<run-id>.log
.local/logs/publish/<run-id>.log
```

`latest.log` 指向最近一次执行。快速查看耗时摘要或完整输出：

```bash
scripts/diagnostics.sh command release
scripts/diagnostics.sh command publish
scripts/diagnostics.sh command publish --full
```

一次本机基线中，本地 release 总计约 36 秒：测试约 5 秒、release 编译约 20 秒、DMG 约 11 秒，签名与组装不足 1 秒。publish 阶段 `git push`、`gh release create/upload` 的真实耗时直接看命令日志。

日志只保存在本机 `.local/logs/`，该目录已被 Git 忽略，不会自动上传。应用运行日志的隐私边界和联合排查方式见 [DIAGNOSTICS.md](DIAGNOSTICS.md)。

## GitHub Actions 构建验证

仓库里有两个 workflow：

- `Tests`：`main` 分支 push 和 pull request 自动触发，执行 `mise run check`（文档链接、shell 语法、设计 token、发布门禁测试、带覆盖率测试与关键业务覆盖率门禁、release 编译）。
- `Release Build Verification`：只支持手动触发，不会因为 push、tag 或 PR 自动运行。

手动验证发布构建：

1. 打开 GitHub 仓库的 **Actions**
2. 选择 **Release Build Verification**
3. 点击 **Run workflow**
该 workflow 会执行：

```bash
mise run check
```

CI 不导入或保存 `Nekutai` 私钥，因此不会组装、签名或上传正式 DMG。正式制品只在持有稳定证书的受控 Mac 上通过本地 `release.sh` 生成。

## 已知限制：未公证

当前发布产物是自签名应用，没有开发者账号签名和 notarization。用户首次打开时可能遇到 Gatekeeper 提示，需要在系统设置中手动允许打开。这不是脚本错误，而是 Apple 对非公证应用的限制。

## 自动更新失败日志

应用内自动更新将 helper 脚本直接交给 `bash`，不写入脚本文件；候选 DMG 放在独立的私有暂存目录。helper 的日志与错误原因都写在 App 自己的数据目录（开发版为 `Pastry Dev`）：

```text
~/Library/Application Support/Pastry/update.log
~/Library/Application Support/Pastry/update_error.txt
```

放在这里而不是 `/tmp`：`/tmp` 是固定且世界可写的路径，其他本机账户可以伪造「更新失败」文本，而 App 下次启动会把它展示在真实窗口里。

如果是 Bundle ID、版本号、签名或安装校验失败，helper 会用错误原因覆盖 `update_error.txt`。旧 App 被重新打开后会读取该文件并弹出更新错误窗口。排查时优先查看 `update.log`，需要确认用户看到的错误文案时再查看 `update_error.txt`。安装脚本会先备份旧版本，再复制新版本；复制失败时会恢复旧 App。

## 发布前检查清单

```bash
git status --short
mise run check
mise run release -- 1.2.3
```

脚本会自动验证 DMG 并从中后台启动正式应用；安装盘视觉和面板交互可在发布前或发布后单独确认，不阻塞 `mise run publish`。本地修改尚未提交时只允许用 `--allow-dirty` 验收本地制品，该参数不能与 `--publish` 同用。
