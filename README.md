<p align="center">
  <img src="docs/screenshots/icon.png" width="96" alt="Pastry icon">
</p>

<h1 align="center">Pastry</h1>

<p align="center">
  <strong>macOS 剪贴板管理工具</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26.0-blue" alt="macOS">
  <img src="https://img.shields.io/badge/Swift-6.0-orange" alt="Swift">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License">
</p>

<p align="center">
  <a href="#功能特点">功能</a> ·
  <a href="#安装">安装</a> ·
  <a href="#文档">文档</a> ·
  <a href="#关联项目">关联项目</a>
</p>

Pastry 用来记录历史剪贴板内容，在需要时快速唤起、搜索、预览、选择并粘贴。它是个人工作流里「临时内容回看」的一层，不建议把长期高频文本都塞进剪贴板收藏；这类内容更适合文本扩展工具，比如作者的另一个项目 [TextFlash](https://github.com/vipic/textflash)。

Vibe 的产物，但细节经过实际使用打磨。布局参考了 [Paste](https://pasteapp.io/)，功能按个人需要持续迭代。

## 界面预览

![Pastry 默认面板与搜索状态](docs/screenshots/showcase.png)

## 功能特点

- **历史剪贴板**：记录文本、链接、图片、文件等常见剪贴内容。启动时后台加载历史，粘贴后按需更新最近列表。
- **设置导航**：只有设置窗口打开时，Pastry 才出现在 Dock 和 ⌘Tab；切走或最小化不会退出，关闭设置后恢复菜单栏模式。面板默认跟随 macOS 外观，也可在「通用 → 应用 → 外观」中固定为浅色或深色。可按分类名称筛选设置页，点击窗口顶部的侧栏按钮可收起或展开导航。滚动设置项时，右侧标题保持可见。
- **快速唤起**：默认 `Command + Shift + V` 打开面板，可在设置里重新录制；注册成功才保存。帮助页区分当前生效的全局唤起键与面板内操作。
- **键盘操作**：方向键移动选中。底部卡带尽量露出移动方向的下一张卡片，换向时如果目标和邻卡都已完整可见，视口保持不动。`Enter` 粘贴，`Command + O` 打开当前链接或文件。`Delete` 删除单张卡片后选中下一张；若删的是最后一张，则选中上一张。
- **搜索过滤**：在卡片导航时按普通字符键，第一键只聚焦搜索栏，从第二键开始输入。也可用 `Command + F` 或工具栏按钮聚焦。停止输入约 150 ms 后开始搜索，清空关键词立即恢复列表。
- **苹果智能**：在设置中开启后，可使用智能找回和每张卡片右键菜单中的智能操作。智能找回分别理解搜索主题和明确条件，结合本地关键词、语义召回与候选重排定位历史，并可查看本次解析结果；智能操作支持文本生成，以及图片文字提取、二维码与条码识别和设备支持时的图片描述。
- **场景备注**：任何条目都可以添加备注，临时记录当时复制这段内容的场景。
- **链接预览**：复制链接后可抓取标题、描述和缩略图，方便回看。
- **文件预览**：文件卡片支持预览和定位原始文件位置。
- **多选操作**：支持区间选择、散选、批量删除和拖拽。选中的记录包含收藏时会先询问；可用左右方向键在「保留收藏」和「全部删除」之间切换，按 `Enter` 执行。
- **隐私排除**：右键点击面板标题栏即可添加排除应用，也可在设置中管理。Pastry 按识别到的来源应用排除，并跳过带敏感、临时或自动生成标记的内容；没有来源标记的后台写入仍可能误归到前台应用，详见[来源识别边界](docs/architecture/clipboard-history.md#来源识别的能力边界)。
- **本地存储**：剪贴板历史通过 macOS 自带的 SQLite3 在后台写入本机私有目录，数据库为明文，使用 FTS5 搜索；面板图片预览使用有限大小的缩略图缓存。

## 基本使用

| 操作 | 快捷键 |
|---|---|
| 唤起 / 关闭面板 | `Command + Shift + V` |
| 聚焦搜索 | 普通字符键（第一键不录入）或 `Command + F` |
| 打开当前链接或文件 | `Command + O` |
| 快速粘贴 | `Command + 1...9`（按住 `Command` 时显示居中大号数字，不遮挡选中边框） |
| 切换全部 / 收藏标签 | `Command + Shift + P` |
| 移动选择 | 方向键 |
| 粘贴选中 | `Enter` |
| 删除选中 | `Delete` |
| 预览 / 更多操作 | 右键菜单 |

正式版启动时会静默检查 GitHub 更新，距上次成功检查不足 24 小时则直接使用缓存。发现新版后，菜单栏图标旁会出现小圆点，右键菜单显示「发现新版本」。不会自动弹窗、下载或安装。开发版不检查正式更新。

点击右键菜单的「检查更新」或「发现新版本」，或在「设置 → 通用 → 应用」的「检查更新」一行点击「立即检查」，即可打开独立小窗。已是最新版时也会显示最近一次发布的更新说明（如有）；有新版时显示版本号和更新说明，由你选择更新或取消。更新说明过长时可滚动阅读。下载时说明保持可见，进度条出现在说明和按钮之间，按钮位置不变。检查失败可稍后重试，或从发布页手动下载。

## 安装

从 [GitHub Releases](https://github.com/vipic/pastry/releases) 下载最新 DMG，打开后将 `Pastry.app` 拖入 `/Applications`。

当前项目没有开发者账号签名和公证，首次打开时可能需要在系统设置里允许运行。点击引导中的「完成并打开面板」会直接打开面板。Pastry 会在首次执行跨应用粘贴时请求辅助功能权限；剪贴板记录和全局快捷键本身不依赖这项授权。

## 文档

- [更新日志](CHANGELOG.md)：面向用户的版本说明。
- [开发说明](docs/DEVELOPMENT.md)：本地构建、经典外观兼容模式、签名证书、调试部署、项目结构。
- [测试说明](docs/TESTING.md)：单测、覆盖率、快照、冒烟和性能检查。
- [发布流程](docs/RELEASE.md)：版本号、DMG、GitHub Releases、自动更新排查。
- [产品说明](docs/PRODUCT.md)：产品定位和功能细节。
- [架构与模块索引](docs/architecture/README.md)：当前架构、模块边界和相关决策入口。
- [架构决策记录](docs/adr/README.md)：选择原因、代价和替代关系。
- [Agent 约定](AGENTS.md)：给代码代理使用的工作约束和验证要求。

SwiftPM 使用 Swift 6，最低系统仍为 macOS 26。`mise run build:app` 只生成签名的 `dist/Pastry.app`；`release` 构建并验收 DMG，`publish` 只发布同一提交的已验收制品。

以上资料随仓库获取，不需要个人代理配置或相邻项目。修改文档后运行 `mise run docs:check`（离线文件链接与索引校验）；完整验证仍使用 `mise run check`。

## 关联项目

- [TextFlash](https://github.com/vipic/textflash)：适合保存并用缩写展开长期、高频文本，与 Pastry 的临时剪贴板历史互补。
- [mac-as-code](https://github.com/vipic/mac-as-code)：可从 GitHub Releases 自动安装 Pastry 的 macOS 配置与恢复脚本。

## 许可

MIT © [vipic](https://github.com/vipic)
