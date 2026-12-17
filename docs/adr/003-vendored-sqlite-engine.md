# ADR-003：vendored SQLite 兼容引擎

## 状态

已被 [ADR-004](004-system-sqlite.md) 替代。原决策于 2026-09-03 根据 `a5691d8` 补录，以下记录当时的构建约束。

## 背景

Pastry 通过 SQLite C API 保存本机历史并使用 FTS5。系统 SQLite 的编译选项和能力不由项目控制。

## 决策

SwiftPM 通过 `CSQLCipher` target 链接仓库内的 `libsqlcipher.a` 与对应头文件，只使用明文 SQLite C API。产物保留用于固定 FTS5 能力，不要求用户安装数据库或在构建时下载依赖。

源码与验证入口：[Package.swift](../../Package.swift)、[DatabaseManager](../../Sources/Pastry/Persistence/DatabaseManager.swift)、[DatabaseManagerTests](../../Tests/PastryTests/DatabaseManagerTests.swift)。

## 代价与备选方案

- 项目需要维护预编译静态库和头文件；当时缺少经核验的可复现构建任务。
- 更新数据库引擎需重新验证目标架构、编译标志、FTS5 与 release 构建。新增平台或 CPU 架构时需要提供对应产物。
- 系统 SQLite 减少随仓库分发的依赖；改用前必须验证支持范围内的 FTS5 能力。引入 ORM 不会消除底层引擎约束，并增加依赖。
