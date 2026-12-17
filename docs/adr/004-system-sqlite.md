# ADR-004：系统 SQLite3

## 状态

已采纳，替代 [ADR-003](003-vendored-sqlite-engine.md)。

## 背景与决策

Pastry 使用普通明文 SQLite 数据库和 FTS5，没有启用 SQLCipher 加密。[SwiftPM 清单](../../Package.swift) 直接链接 macOS 的 `libsqlite3`，[数据库管理器](../../Sources/Pastry/Persistence/DatabaseManager.swift) 与测试均导入 `SQLite3`。不改动 `clips.db` 路径、表结构、WAL 策略或搜索语法，不在启动时转换或重建用户数据库。

## 理由、代价与验证

保留静态兼容库可固定编译选项，但必须自行维护预编译产物和头文件。改用系统库后，数据库引擎由系统更新，版本和编译选项也随系统变化。最低系统仍为 macOS 26；在支持的系统上运行 `mise run test -- --filter DatabaseManagerTests`，用[隔离数据库测试](../../Tests/PastryTests/DatabaseManagerTests.swift) 验证明文库重开、旧 FTS5 结构修复、全文搜索与事务回滚。不可读文件仍按原有保护逻辑停止初始化。
